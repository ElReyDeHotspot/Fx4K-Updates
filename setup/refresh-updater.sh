#!/bin/sh
# Refresh the public signed-feed client on an already enrolled box.
set -eu
PATH=/opt/nvtl/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
LD_LIBRARY_PATH=/opt/nvtl/lib:/opt/nvtl/data/branding/lib
export LD_LIBRARY_PATH
umask 077
dir=/data/.fx4k-updates
root=/data/qmanager-inseego
fail() { echo "Fx4K updater refresh: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || fail 'use a root SSH session'
for path in "$dir" "$dir/feed.pub" "$dir/fx4k-update" "$dir/fx4k-update.previous" "$root/state/fx4k-release"; do
    test ! -L "$path" || fail 'unsafe installation path'
done
test -x "$dir/fx4k-update" && test -s "$root/state/fx4k-release" || fail 'enroll this box first'
test "$(usign -F -p "$dir/feed.pub")" = ae7a3715b6f2a0ac || fail 'the enrollment key does not match'
identity=$(read_atcmd ATI)
printf '%s\n' "$identity" | tr -d '\r' | grep -qx 'Model: FX4210' || fail 'unsupported model'
printf '%s\n' "$identity" | grep -Eq '^Revision: 2\.27\.1 +SVN 7([[:space:]]|$)' || fail 'unsupported firmware'
exec 7>"$dir/refresh.lock"
flock -n 7 || fail 'another updater refresh is running'
tmp=$(mktemp "$dir/client.XXXXXXXX")
trap 'rm -f "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
curl -q -fsS --proto '=https' --connect-timeout 12 --max-time 60 \
  'https://raw.githubusercontent.com/ElReyDeHotspot/Fx4K-Updates/ec43ff424a4acbf781b0283cb9206e2eb273a26f/setup/fx4k-update' -o "$tmp"
printf '%s  %s\n' 9d926db5544cd7a1667056a6633e1a275765394ce9e7589cc704dbdc8cf6975a "$tmp" | sha256sum -c -
sh -n "$tmp"
# The candidate verifies the currently published feed with the existing key.
# It takes the client lock itself; acquire it here only after that check exits.
sh "$tmp" --check
exec 8>"$dir/client.lock"
flock -n 8 || fail 'an update check started; retry after it finishes'
test -e "$dir/fx4k-update.previous" || cp -p "$dir/fx4k-update" "$dir/fx4k-update.previous"
chmod 700 "$tmp"
mv "$tmp" "$dir/fx4k-update"
sync
echo 'Signed updater refreshed and feed verified. Run /data/.fx4k-updates/fx4k-update to install.'
