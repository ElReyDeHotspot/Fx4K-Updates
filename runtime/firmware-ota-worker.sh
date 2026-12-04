#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/firmware-ota-native.sh"
default_off=false
action=${1:-};case "$action" in default-off) default_off=true;action=block;ota_default_applied && exit 0;; block|allow) ;; *) exit 2;;esac
exec 9>"$QM_RUN/firmware-ota-job.lock"
limit=30;[ "$default_off" = false ] || limit=600
n=0;until flock -n 9;do n=$((n+1));[ "$n" -lt "$limit" ] || exit 1;sleep 0.1;done
[ "$default_off" = false ] || { ota_default_applied && exit 0; }
message='Firmware OTA control did not complete. Refresh its status before retrying.'
failed(){
    trap - EXIT HUP INT TERM
    for pid in "${ota_watch_pid:-}" "${ota_command_pid:-}";do [ -z "$pid" ] || { kill "$pid" 2>/dev/null;wait "$pid" 2>/dev/null; };done
    rm -f "$QM_RUN/firmware-ota-output"
    ota_write failed "$action" "$message";exit 1
}
trap failed EXIT
trap 'exit 1' HUP INT TERM
ota_policy_lock(){
    local attempts=0
    if [ "$default_off" = false ];then flock -n "$1";return;fi
    until flock -n "$1";do attempts=$((attempts+1));[ "$attempts" -lt 600 ] || return 1;sleep 0.1;done
}
exec 8>"$QM_RUN/deploy.lock";ota_policy_lock 8 || { message='A QManager update is running. Wait for it to finish.';exit 1; }
exec 7>"$QM_RUN/network-write.lock";ota_policy_lock 7 || { message='A network or SIM change is running. Wait for it to finish.';exit 1; }
ota_capable || { message='The FOTA URL configuration is not supported or has an unknown override. No vendor configuration was overwritten.';exit 1; }
case "$(uci -q get runlevel.rl.current)" in 3|4) ;; *) message='Wake the router into its normal operating mode before changing OTA protection.';exit 1;;esac
ota_write running "$action" 'Applying firmware OTA protection. Cellular service remains active.'
if [ "$action" = block ];then
    ota_block || exit 1
    if [ "$default_off" = true ];then
        ota_status | jq -e '.blocked==true and .config_redirected==true and .persistent==true and .updater_running==true' >/dev/null || exit 1
        ota_default_record || { message='OTA is OFF, but recording the default policy failed.';exit 1; }
    fi
    ota_write complete "$action" 'OTA OFF: configured firmware update addresses are redirected locally and automatic polling is disabled.'
else
    ota_allow || exit 1
    ota_write complete "$action" 'OTA ON: original firmware update addresses and the saved polling setting were restored.'
fi
rm -f "$QM_RUN/firmware-ota-output"
trap - EXIT HUP INT TERM
