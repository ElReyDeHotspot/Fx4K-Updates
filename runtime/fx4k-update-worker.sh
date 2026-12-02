#!/bin/sh
set -eu
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/fx4k-update-native.sh"
action=${1:-}
case "$action" in check|install) ;; *) exit 2;; esac
exec 9>"$QM_RUN/fx4k-update-job.lock"
n=0
until flock -n 9; do
    n=$((n+1)); [ "$n" -lt 30 ] || exit 1
    sleep 0.1
done
published=''
failed() {
    trap - EXIT HUP INT TERM
    fx4k_write failed "$action" "$published" 'The signed update did not complete. Check your Internet connection and try again. If this repeats, follow the recovery guide.'
    exit 1
}
trap failed EXIT
trap 'exit 1' HUP INT TERM
fx4k_write checking "$action" '' ''
"$fx4k_client" --check > "$QM_RUN/fx4k-update.log" 2>&1
published=$(sed -n 's/^Feed signature verified\. Published package: \(.*\)\.$/\1/p' "$QM_RUN/fx4k-update.log")
printf '%s\n' "$published" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\+inseego\.[0-9]+-[0-9]+$'
if [ "$action" = install ]; then
    fx4k_write installing "$action" "$published" 'Installing the signed update. This page reconnects automatically.'
    "$fx4k_client" --upgrade >> "$QM_RUN/fx4k-update.log" 2>&1
    fx4k_write complete "$action" "$published" 'CustomGUI is updated and verified. Reload this page to load the new interface.'
else
    fx4k_write checked "$action" "$published" 'The update feed signature was verified.'
fi
trap - EXIT HUP INT TERM
