#!/bin/sh
set -eu
PATH=/opt/nvtl/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077

root=/data/qmanager-inseego
run=/var/run/qmanager-inseego
release=$root/state/fx4k-release
version='@VERSION@'
digest='@SHA@'
bytes='@SIZE@'
previous='@PREVIOUS@'
patch_hash='@DELTA@'

fail() { echo "CustomGUI update: $*" >&2; exit 1; }
test ! -L "$root" && test ! -L "$root/state" && test ! -L "$release" \
    && grep -qx 1 "$root/QMI-INSEEGO-1" && test -s "$release" || fail 'this installation is not enrolled'
identity=$(/opt/nvtl/bin/read_atcmd ATI)
printf '%s\n' "$identity" | tr -d '\r' | grep -qx 'Model: FX4210' || fail 'unsupported device'
printf '%s\n' "$identity" | grep -Eq '^Revision: 2\.27\.1 +SVN 7([[:space:]]|$)' || fail 'unsupported firmware'
unset identity
test ! -L "$run" || fail 'unsafe runtime directory'
mkdir -p "$run"
exec 8>"$run/deploy.lock"
flock -n 8 || fail 'another CustomGUI deployment is running'
read -r current current_hash < "$release" || fail 'could not read the enrolled release'
if [ "$current $current_hash" = "$version $digest" ]; then
    echo "CustomGUI $version is already installed."
    exit 0
fi
printf '%s\n' "$previous" | grep -Fxq "$current $current_hash" || fail 'this delta does not apply to the installed release'
# postinst already runs under opkg's global lock. Even compare-versions attempts
# to take that lock on this firmware, so compare this feed's strict version
# format without starting a nested opkg process.
awk -v candidate="$version" -v installed="$current" 'BEGIN {
    split(candidate,a,/[.+-]/); split(installed,b,/[.+-]/)
    for(i=1;i<=6;i++) { if(i==4) continue
        if((a[i]+0)>(b[i]+0)) exit 0
        if((a[i]+0)<(b[i]+0)) exit 1
    }
    exit 1
}' || fail 'refusing a downgrade or mismatched rebuild'
test -f "$root/config/auth.json" && test ! -L "$root/config/auth.json" || fail 'CustomGUI authentication state is missing'
auth_before=$(sha256sum "$root/config/auth.json")
available=$(df -Pk /data | awk 'NR == 2 {print $4}')
test "$((available * 1024))" -ge "$((bytes * 3 + 64 * 1024 * 1024))" || fail 'insufficient space for staging and rollback'
job=$(mktemp -d /data/.fx4k-update.XXXXXXXX)

rollback() {
    trap - EXIT HUP INT TERM
    set +e
    ok=1
    if [ -f "$job/touched" ]; then
        while IFS= read -r file; do
            if [ -f "$job/backup/$file" ]; then
                cp -p "$job/backup/$file" "$root/$file.fx4k-new" &&
                    mv -f "$root/$file.fx4k-new" "$root/$file" || ok=0
            else
                rm -f "$root/$file" || ok=0
            fi
            rm -f "$root/$file.fx4k-new"
        done < "$job/touched"
        sh "$root/service.sh" bind || ok=0
    fi
    rm -f "$release.new"
    echo "CustomGUI update failed. Rollback success: $ok. Staged files: $job" >&2
    exit 1
}
trap rollback EXIT
trap 'exit 1' HUP INT TERM

cp /data/.fx4k-updates/incoming.tar.gz "$job/runtime.tar.gz"
printf '%s  %s\n' "$patch_hash" "$job/runtime.tar.gz" | sha256sum -c -
mkdir "$job/new" "$job/backup"
tar -tzf "$job/runtime.tar.gz" > "$job/files"
sed -i 's|^\./||' "$job/files"
while IFS= read -r file; do
    case "$file" in
        ''|/*|*//*|*[!A-Za-z0-9_./@+-]*|config/*|state/*|settings/*|vendor/*) fail 'invalid runtime path' ;;
    esac
    case "/$file/" in */../*|*/./*) fail 'invalid runtime path' ;; esac
    part=$root
    remainder=$file
    while [ -n "$remainder" ]; do
        part="$part/${remainder%%/*}"
        test ! -L "$part" || fail 'runtime path contains a symlink'
        case "$remainder" in */*) remainder=${remainder#*/} ;; *) remainder= ;; esac
    done
    if [ -e "$root/$file" ]; then test -f "$root/$file" || fail 'unexpected existing runtime path'; fi
done < "$job/files"
tar -xzf "$job/runtime.tar.gz" -C "$job/new"
while IFS= read -r file; do
    test -f "$job/new/$file" && test ! -L "$job/new/$file" || fail 'unexpected staged file'
    case "$file" in *.sh) sh -n "$job/new/$file" || fail 'invalid runtime script' ;; esac
    (cd "$job/new"; sha256sum "$file") >> "$job/files.sha256"
done < "$job/files"
exec 7>"$run/network-write.lock"
flock -n 7 || fail 'a network settings change is in progress'

: > "$job/touched"
sh "$root/service.sh" stop
while IFS= read -r file; do
    parent=$(dirname "$file")
    mkdir -p "$root/$parent" "$job/backup/$parent"
    if [ -f "$root/$file" ]; then cp -p "$root/$file" "$job/backup/$file"; fi
    printf '%s\n' "$file" >> "$job/touched"
    test ! -e "$root/$file.fx4k-new" && test ! -L "$root/$file.fx4k-new" || fail 'unexpected temporary path'
    cp -p "$job/new/$file" "$root/$file.fx4k-new"
    mv -f "$root/$file.fx4k-new" "$root/$file"
    # Reproducible archives use epoch mtimes. Preserve content hashes, but give
    # changed web files a deployment timestamp so If-Modified-Since cannot
    # validate a cached predecessor HTML/RSC page after this update.
    case "$file" in www/*) touch "$root/$file";; esac
done < "$job/files"
(cd "$root"; sha256sum -c "$job/files.sha256" > "$job/verify.log")
test "$auth_before" = "$(sha256sum "$root/config/auth.json")" || fail 'authentication file changed'
sh "$root/service.sh" bind
n=0
until wget -q -O - http://127.0.0.1/health.txt | grep -qx QMI-INSEEGO-1; do
    n=$((n + 1))
    test "$n" -lt 30 || fail 'web health check timed out'
    sleep 1
done
ubus call service list '{"name":"qmanager-inseego"}' |
    jq -e '.["qmanager-inseego"].instances | .web.running and .native.running' >/dev/null
test ! -e "$release.new" && test ! -L "$release.new" || fail 'unexpected release marker'
printf '%s %s\n' "$version" "$digest" > "$release.new"
sync
mv -f "$release.new" "$release"
trap - EXIT HUP INT TERM
sync
case "$job" in /data/.fx4k-update.*) rm -rf "$job" ;; esac
echo "CustomGUI $version installed and verified."
