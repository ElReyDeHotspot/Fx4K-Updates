#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/live-traffic-native.sh"
cgi_headers;cgi_handle_options
reject(){ cgi_error traffic_request "$1";exit 0; }
case "${REQUEST_METHOD:-}" in
GET) lt_status;;
POST)
 cgi_read_post
 native_identity_guard || reject 'Live Traffic requires the supported FX4210 firmware.'
 printf '%s' "$POST_DATA" | jq -e '.confirmed==true' >/dev/null || reject 'Confirm this traffic setting change.'
 action=$(printf '%s' "$POST_DATA" | jq -er '.action|select(.=="monitor" or .=="clear" or .=="blocklist")') || reject 'Choose a traffic action.'
 exec 6>"$QM_RUN/live-traffic-action.lock";flock -n 6 || reject 'A traffic request is already starting.'
 if [ "$action" = blocklist ];then
    exec 9>"$QM_RUN/blocklist-job.lock";flock -n 9 || reject 'The block list is being applied.'
    if lt_json "$QM_RUN/blocklist-job.json" | jq -e --argjson now "$(date +%s)" '.phase=="starting" and (.updated_at|type)=="number" and $now-.updated_at<15' >/dev/null;then reject 'A block-list request is starting.';fi
    config=$(printf '%s' "$POST_DATA" | jq -c .blocklist | lt_block_validate) || reject 'Use valid domain names and unicast MAC addresses.'
    router_mac=$(cat /sys/class/net/br-lan/address)
    printf '%s' "$config" | jq -e --arg mac "$router_mac" 'all(.devices[];.mac!=$mac)' >/dev/null || reject 'Do not block the router itself.'
    printf '%s\n' "$config" > "$QM_RUN/blocklist-pending.new" && chmod 600 "$QM_RUN/blocklist-pending.new" && mv "$QM_RUN/blocklist-pending.new" "$QM_RUN/blocklist-pending.json" || reject 'Could not stage the block list.'
    . "$QM_ROOT/network.sh"
    command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/blocklist-worker.sh"]')
    jq -n --argjson at "$(date +%s)" '{phase:"starting",message:"Starting block-list update.",updated_at:$at}' > "$QM_RUN/blocklist-job.json"
    net_spawn qmi-blocklist "$command" || reject 'Could not start the block-list worker.'
    lt_status;exit 0
 fi
 exec 8>"$QM_RUN/deploy.lock";flock -n 8 || reject 'A QManager update is running.'
 exec 7>"$QM_RUN/network-write.lock";flock -n 7 || reject 'A network operation is running.'
 if [ "$action" = monitor ];then
    enabled=$(printf '%s' "$POST_DATA" | jq -er '.enabled|select(type=="boolean")|tostring') || reject 'Choose monitoring ON or OFF.'
    if [ "$enabled" = true ];then lt_start || reject 'Kernel flow accounting or the verified collector is unavailable.'
    else ubus call service delete '{"name":"qmi-live-traffic"}' >/dev/null 2>&1 || true;fi
    lt_monitor_save "$enabled" || reject 'Could not save the monitoring preference.'
 else
    if lt_running;then pid=$(ubus call service list '{"name":"qmi-live-traffic"}'|jq -r '.["qmi-live-traffic"].instances.collector.pid');case "$pid" in ''|*[!0-9]*) reject 'Collector PID is unavailable.';;esac;[ "$(readlink "/proc/$pid/exe")" = "$QM_ROOT/bin/live-traffic" ] || reject 'The running collector could not be verified.';kill -USR1 "$pid" || reject 'Could not clear live history.'
    else [ ! -L "$lt_stats" ] && rm -f "$lt_stats" || reject 'Unexpected traffic history path.';fi
 fi
 lt_status;;
*) cgi_method_not_allowed;;
esac
