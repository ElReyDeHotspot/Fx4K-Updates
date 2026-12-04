#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/network.sh"
. "$QM_ROOT/sqm-native.sh"
cgi_headers;cgi_handle_options
sqm_api_lock(){ local n=0;until flock -n "$1";do n=$((n+1));[ "$n" -lt 20 ] || return 1;sleep 0.1;done; }
sqm_reject(){ cgi_error sqm_request "$1";exit 0; }
case "${REQUEST_METHOD:-}" in
GET) sqm_status;;
POST)
    cgi_read_post
    native_identity_guard && sqm_capable || sqm_reject 'SQM requires the supported FX4210 kernel with HTB, FQ-CoDel and IFB.'
    action=$(printf '%s' "$POST_DATA" | jq -er '.action|select(.=="apply" or .=="disable" or .=="test" or .=="smart" or .=="smart_cancel" or .=="adaptive_start")') || sqm_reject 'Choose Apply or Disable SQM.'
    printf '%s' "$POST_DATA" | jq -e '.confirmed==true' >/dev/null || sqm_reject 'Confirm the SQM change.'
    exec 9>"$QM_RUN/sqm.lock";flock -n 9 || sqm_reject 'Another SQM change is running.'
    if [ "$action" = smart_cancel ];then
        net_running qmi-sqm-smart || sqm_reject 'No Smart Tune is running.'
        touch "$QM_RUN/sqm-smart-cancel"
        sqm_status;exit 0
    fi
    net_running qmi-sqm-smart && sqm_reject 'Smart Tune is running. Cancel it or wait for it to finish.'
    exec 8>"$QM_RUN/deploy.lock";flock -n 8 || sqm_reject 'A QManager update is running.'
    exec 7>"$QM_RUN/network-write.lock";sqm_api_lock 7 || sqm_reject 'A network or SIM operation is running.'
    net_running qmi-sqm-test && sqm_reject 'A bufferbloat test is running. Wait for it to finish.'
    if [ "$action" = test ] || [ "$action" = smart ];then
        if sqm_read_config | jq -e '.mode=="adaptive" and .enabled==true' >/dev/null;then sqm_reject 'Apply manual limits before bulk calibration/testing. Continuous Smart uses live RTT feedback; client-side tests can run while it adapts.';fi
        for c in iperf3 ping;do command -v "$c" >/dev/null || sqm_reject 'A required test tool is missing.';done
        printf '%s' "$POST_DATA" | jq -e '.device|type=="string" and (explode|all(.==95 or (.>=48 and .<=57) or (.>=97 and .<=122)))' >/dev/null || sqm_reject 'Choose a valid WAN for the test.'
        dev=$(printf '%s' "$POST_DATA" | jq -r .device);sqm_device_valid "$dev" || sqm_reject 'Choose a cellular or Wi-Fi WAN interface.'
        if [ "$action" = smart ];then
            rm -f "$QM_RUN/sqm-smart-cancel"
            jq -n --arg dev "$dev" '{device:$dev}' > "$QM_RUN/sqm-smart-request.json"
            printf '%s\n' '{"status":"running","phase":"queued","message":"Starting Smart Tune.","probes":0,"max_probes":6}' > "$QM_RUN/sqm-smart.json"
            command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/sqm-smart.sh"]')
            if ! net_spawn qmi-sqm-smart "$command";then
                printf '%s\n' '{"status":"error","phase":"failed","message":"Smart Tune did not start. SQM settings were not changed."}' > "$QM_RUN/sqm-smart.json"
                sqm_reject 'Could not start Smart Tune.'
            fi
            sqm_status;exit 0
        fi
        jq -n --arg dev "$dev" '{device:$dev}' > "$QM_RUN/sqm-test-request.json"
        printf '%s\n' '{"status":"running","phase":"queued","message":"Starting the bufferbloat test."}' > "$QM_RUN/sqm-test.json"
        command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/sqm-test.sh"]')
        net_spawn qmi-sqm-test "$command" || sqm_reject 'Could not start the bufferbloat test.'
        sqm_status;exit 0
    fi
    old=$(sqm_read_config) || sqm_reject 'Saved SQM settings are invalid.'
    if [ "$action" = apply ] || [ "$action" = adaptive_start ];then
        if [ "$action" = adaptive_start ];then
            printf '%s' "$POST_DATA" | jq '{schema:1,enabled:true,mode:"adaptive",boot,device,upload_kbps:.adaptive.base_upload_kbps,download_kbps:.adaptive.base_download_kbps,
              adaptive:(.adaptive|{min_upload_kbps,base_upload_kbps,max_upload_kbps,min_download_kbps,base_download_kbps,max_download_kbps,target_ms,follow_cellular})}' > "$QM_RUN/sqm-request.json"
        else
        printf '%s' "$POST_DATA" | jq '{schema:1,enabled:true,boot,device,upload_kbps,download_kbps}' > "$QM_RUN/sqm-request.json"
        fi
        sqm_valid_config "$QM_RUN/sqm-request.json" || sqm_reject 'Choose a WAN and whole-number rates from 100 to 2500000 kbit/s.'
        next=$(cat "$QM_RUN/sqm-request.json")
        if [ "$action" = adaptive_start ];then next=$(sqm_effective_config "$next") || sqm_reject 'Could not resolve the active cellular interface.';fi
    else next=$(printf '%s' "$old" | jq '.enabled=false|.boot=false');fi
    sqm_stop || sqm_reject 'SQM cleanup was refused because ownership changed. Other traffic-control rules were retained.'
    if [ "$action" = apply ] || [ "$action" = adaptive_start ];then
        dev=$(printf '%s' "$next" | jq -r .device);upload=$(printf '%s' "$next" | jq -r .upload_kbps);download=$(printf '%s' "$next" | jq -r .download_kbps)
        if ! sqm_attach "$dev" "$upload" "$download";then
            sqm_reconcile || true
            sqm_reject 'SQM could not attach. The WAN may be down or its hooks are already in use. Previous saved settings were retained.'
        fi
    fi
    rm -f "$QM_RUN/sqm-adaptive.json"
    if ! printf '%s\n' "$next" > "$sqm_config.new" || ! mv "$sqm_config.new" "$sqm_config";then
        sqm_stop || true;sqm_reconcile || true;sqm_reject 'Could not save SQM settings; previous settings were retained.'
    fi
    if [ "$action" = apply ] || [ "$action" = adaptive_start ];then
        command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/sqm-worker.sh"]')
        if [ "$action" = adaptive_start ];then sqm_adaptive_start_worker || sqm_reject 'Continuous control did not start. Refresh status.'
        else net_spawn qmi-sqm "$command" || sqm_reject 'Queues are installed, but the reconnect monitor did not start. Refresh status.'
        fi
    else net_stop qmi-sqm;fi
    sqm_status;;
*) cgi_method_not_allowed;;
esac
