#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/live-traffic-native.sh"
exec 8>"$QM_RUN/deploy.lock";n=0;until flock -n 8;do n=$((n+1));[ "$n" -lt 600 ] || exit 1;sleep 0.1;done
exec 7>"$QM_RUN/network-write.lock";n=0;until flock -n 7;do n=$((n+1));[ "$n" -lt 600 ] || exit 1;sleep 0.1;done
if jq -e '.enabled==true' "$lt_cfg" >/dev/null 2>&1;then
    ubus call service delete '{"name":"qmi-live-traffic"}' >/dev/null 2>&1 || true
    lt_start || true
fi
lt_block_resume && lt_block_monitor
