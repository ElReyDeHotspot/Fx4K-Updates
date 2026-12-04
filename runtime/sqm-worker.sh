#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/sqm-native.sh"
while cfg=$(sqm_effective_config) && printf '%s' "$cfg" | jq -e '.enabled==true' >/dev/null;do
    mode=$(printf '%s' "$cfg" | jq -r '.mode//"manual"')
    dev=$(printf '%s' "$cfg" | jq -r .device)
    if [ "$mode" = adaptive ];then sqm_adaptive_poll "$dev";fi
    (
        exec 8>"$QM_RUN/deploy.lock";flock -n 8 || exit 0
        exec 7>"$QM_RUN/network-write.lock";flock -n 7 || exit 0
        current=$(sqm_effective_config) || exit 0
        [ "$current" = "$cfg" ] || exit 0
        sqm_reconcile "$cfg" >/dev/null 2>&1 || exit 0
        if [ "$mode" = adaptive ];then sqm_adaptive_tick "$cfg" >/dev/null 2>&1 || true;fi
    )
    if [ "$mode" = adaptive ];then sleep 2;else sleep 5;fi
done
