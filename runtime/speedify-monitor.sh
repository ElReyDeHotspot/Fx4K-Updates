#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/speedify-native.sh"
last=0
while sp_running;do
    sp_collect_status || true
    state=$(jq -r '.state//"UNKNOWN"' "$QM_RUN/speedify-live.json" 2>/dev/null) || state=UNKNOWN
    now=$(cut -d. -f1 /proc/uptime)
    attempt=false
    if [ "$state" = LOGGED_IN ] && [ "$((now-last))" -gt 30 ];then attempt=true;last=$now;fi
    (
        exec 8>"$QM_RUN/deploy.lock";flock -n 8 || exit 0
        exec 7>"$QM_RUN/network-write.lock";flock -n 7 || exit 0
        if [ "$attempt" = true ] && jq -e '.connect_requested==true' "$sp_config" >/dev/null 2>&1;then sp_cli connect closest >/dev/null 2>&1 || true;fi
        # The official UI can change vendor settings. Do not route LAN over a
        # TCP/PEP configuration unsupported by the stock kernel.
        if [ "$state" = CONNECTED ] && ! jq -e '.settings.pep==false and (.settings.transportMode|ascii_downcase)=="udp" and .settings.enableDefaultRoute==true' "$QM_RUN/speedify-live.json" >/dev/null 2>&1;then
            sp_lan_off;touch "$QM_RUN/speedify-network-error";exit 0
        fi
        if sp_reconcile && sp_lan_sync "$state";then rm -f "$QM_RUN/speedify-network-error"
        else sp_lan_off;touch "$QM_RUN/speedify-network-error";fi
    ) >/dev/null 2>&1
    sleep 5
done
sp_lan_off >/dev/null 2>&1 || true
