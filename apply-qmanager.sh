#!/bin/sh
set -eu
PATH=/opt/nvtl/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077

root=/data/qmanager-inseego
run=/var/run/qmanager-inseego
PATH="$root/bin:$PATH"
export PATH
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

# Older full installations can contain coreutils-stat's IPK without having
# installed it. The old service sources native.sh even for "stop", so repair
# this prerequisite before stopping it or touching the runtime file list.
# The candidate belongs to the already hash-verified signed delta. Keeping
# this prerequisite across rollback lets the predecessor start again too.
if [ "$(stat -c %u "$run" 2>/dev/null || true)" != 0 ];then
    # This IPK is already part of the supported full-install baseline. Pin it
    # explicitly and extract only its stat executable, without recursively
    # invoking opkg while postinst owns opkg's global lock.
    stat_package=$root/dependencies/coreutils-stat_9.3-1_aarch64_cortex-a53.ipk
    test ! -L "$root/dependencies" && test -f "$stat_package" && test ! -L "$stat_package" || fail 'bundled stat prerequisite is missing'
    printf '%s  %s\n' d092e248cede33290fa7cc18d1137a83ab56d6b8f249f573ab8f6b0a43f9c9ae "$stat_package" | sha256sum -c - >/dev/null || fail 'bundled stat prerequisite checksum failed'
    mkdir -p "$job/bootstrap/usr/libexec"
    tar -xzOf "$stat_package" ./data.tar.gz > "$job/stat-data.tar.gz"
    tar -xzf "$job/stat-data.tar.gz" -C "$job/bootstrap" ./usr/libexec/stat-coreutils
    candidate=$job/bootstrap/usr/libexec/stat-coreutils
    printf '%s  %s\n' 06d53f3a1470a66560f89775dbb01d3ad8204bc6aa320001777f319b07557205 "$candidate" | sha256sum -c - >/dev/null || fail 'stat executable checksum failed'
    test -f "$candidate" && test ! -L "$candidate" && test -x "$candidate" || fail 'stat prerequisite is not executable'
    test "$("$candidate" -c %u "$run")" = 0 || fail 'stat prerequisite cannot verify the runtime directory owner'
    test "$("$candidate" -c %u "$root")" = 0 || fail 'the installation directory is not root-owned'
    test ! -L "$root/bin" && test -d "$root/bin" || fail 'unsafe application tool directory'
    test "$("$candidate" -c %u "$root/bin")" = 0 || fail 'the application tool directory is not root-owned'
    test ! -e "$root/bin/stat" && test ! -L "$root/bin/stat" || fail 'an existing application stat tool is unusable'
    stat_tmp=$(mktemp "$root/bin/.stat-bootstrap.XXXXXXXX")
    cp "$candidate" "$stat_tmp" && chmod 755 "$stat_tmp" &&
        test "$("$stat_tmp" -c %u "$run")" = 0 && mv "$stat_tmp" "$root/bin/stat" || {
        rm -f "$stat_tmp";fail 'could not install the stat prerequisite';
    }
    sync
    echo 'Installed verified application stat prerequisite.'
fi

: > "$job/touched"
services=$(ubus call service list '{"name":"qmanager-inseego"}') || fail 'could not inspect the QManager service before update'
printf '%s' "$services" | jq -e 'type=="object"' >/dev/null || fail 'invalid QManager service status'
if printf '%s' "$services" | jq -e 'has("qmanager-inseego")' >/dev/null;then
    sh "$root/service.sh" stop
else
    echo 'QManager is already stopped; continuing the signed update.'
fi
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
