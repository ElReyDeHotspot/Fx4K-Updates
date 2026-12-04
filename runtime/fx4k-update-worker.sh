#!/bin/sh
set -eu
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/fx4k-update-native.sh"
action=${1:-}
case "$action" in check|install|auto) ;; *) exit 2;; esac
exec 9>"$QM_RUN/fx4k-update-job.lock"
n=0
until flock -n 9; do
    n=$((n+1)); [ "$n" -lt 30 ] || exit 1
    sleep 0.1
done
[ "$action" != auto ] || { fx4k_auto_enabled || exit 0; }
published=''
failed() {
    trap - EXIT HUP INT TERM
    if [ "$action" = auto ];then fx4k_auto_record 3600 failed || true;fi
    fx4k_write failed "$action" "$published" 'The signed update did not complete. Check your Internet connection and try again. If this repeats, follow the recovery guide.'
    exit 1
}
trap failed EXIT
trap 'exit 1' HUP INT TERM
native_identity_guard || exit 1
if [ "$action" = auto ];then fx4k_auto_record 3600 checking;fi
fx4k_write checking "$action" '' ''
"$fx4k_client" --check > "$QM_RUN/fx4k-update.log" 2>&1
published=$(sed -n 's/^Feed signature verified\. Published package: \(.*\)\.$/\1/p' "$QM_RUN/fx4k-update.log")
printf '%s\n' "$published" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\+inseego\.[0-9]+-[0-9]+$'
if [ "$action" = auto ];then
    current=$(awk '{print $1}' "$fx4k_release")
    if ! fx4k_auto_enabled || ! fx4k_newer "$published" "$current";then
        fx4k_write checked "$action" "$published" 'Signed QManager feed checked. No automatic installation was required.'
        hours=$(fx4k_json "$fx4k_auto_config" | jq -r '.interval_hours//24');fx4k_auto_record "$((hours*3600))" checked
        trap - EXIT HUP INT TERM;exit 0
    fi
fi
if [ "$action" = auto ];then
    . "$QM_ROOT/firmware-ota-native.sh"
    if ! (exec 8>"$QM_RUN/firmware-ota-job.lock";flock -n 8 && ota_idle);then
        fx4k_auto_record 3600 deferred
        fx4k_write checked "$action" "$published" 'QManager update deferred while the Inseego firmware updater is busy or unverified. It will retry later.'
        trap - EXIT HUP INT TERM;exit 0
    fi
fi
if [ "$action" = install ] || [ "$action" = auto ]; then
    fx4k_write installing "$action" "$published" 'Installing the signed update. This page reconnects automatically.'
    "$fx4k_client" --upgrade >> "$QM_RUN/fx4k-update.log" 2>&1
    fx4k_write complete "$action" "$published" 'QManager is updated and verified. Reload this page to load the new interface.'
else
    fx4k_write checked "$action" "$published" 'The update feed signature was verified.'
fi
if [ "$action" = auto ];then
    hours=$(fx4k_json "$fx4k_auto_config" | jq -r '.interval_hours//24');fx4k_auto_record "$((hours*3600))" complete
fi
trap - EXIT HUP INT TERM
