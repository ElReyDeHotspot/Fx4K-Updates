#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/network.sh"
. "$QM_ROOT/dns-native.sh"
case "${1:-}" in wifi) kind=wifi;;apn) kind=apn;;mode) kind=mode;;*) exit 1;;esac
pending=$QM_RUN/oem-$kind-pending.json
error=$QM_RUN/oem-$kind-error
job=$QM_RUN/oem-$kind-job.json
trap 'rm -f "$pending" "$error"' EXIT
trap 'exit 1' HUP INT TERM
write(){ jq -n --arg phase "$1" --arg message "$2" --argjson at "$(date +%s)" '{phase:$phase,message:$message,updated_at:$at}' > "$job.new" && mv "$job.new" "$job"; }
fail(){ write failed "$1";exit 1; }
exec 8>"$QM_RUN/deploy.lock";n=0;until flock -n 8;do n=$((n+1));[ "$n" -lt 100 ] || fail 'A QManager update is running. Retry shortly.';sleep 0.1;done
exec 7>"$QM_RUN/network-write.lock";n=0;until flock -n 7;do n=$((n+1));[ "$n" -lt 100 ] || fail 'Another network operation is running. Retry shortly.';sleep 0.1;done
native_identity_guard && nd_capable || fail 'Verified OEM controls are unavailable.'
write applying 'Saving the OEM settings and checking readback.'
if "$nd_helper" "$kind-apply" < "$pending" > /dev/null 2> "$error";then
 write complete 'OEM settings saved and read back. Refresh to load the current settings.'
else
 message=$(head -c 300 "$error");write failed "${message:-OEM settings could not be applied. Refresh before retrying.}"
fi
# OEM Wi-Fi changes may recreate the station radio; restore an existing WAN
# through its owned worker after releasing the shared network lock.
if [ "$kind" = wifi ] && jq -e '.enabled==true' "$QM_ROOT/config/wifi-wan.json" >/dev/null 2>&1;then
 flock -u 7
 command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/wifiwan-worker.sh","resume"]')
 net_spawn qmi-wifiwan "$command" || true
fi
