#!/bin/sh
# Private job state; activation codes are never included in status or logs.
esim_agent=$QM_ROOT/bin/modem-agent
esim_state=$QM_RUN/esim-status.json
esim_info=$QM_RUN/esim-info.json
esim_payload=$QM_RUN/esim-request.json
. "$QM_ROOT/esim-guide.sh"
esim_write() {
    jq -n --arg phase "$1" --arg action "$2" --arg message "$3" --argjson at "$(date +%s)" \
        '{phase:$phase,action:$action,message:$message,updated_at:$at}' > "$esim_state.new" && mv "$esim_state.new" "$esim_state"
}
esim_status() {
    local state info available guide apn modem service wifi_ready
    state=$(cat "$esim_state" 2>/dev/null) || state='{}'
    info=$(cat "$esim_info" 2>/dev/null) || info=null
    guide=$(esim_guide_read) || guide='{"step":"idle"}'
    apn=$(cat "$QM_RUN/esim-apn.json" 2>/dev/null) || apn=null
    modem=$(cat "$QM_RUN/esim-modem.json" 2>/dev/null) || modem=null
    service=$(cat "$QM_RUN/esim-service.json" 2>/dev/null) || service=null
    wifi_ready=false
    if [ -f "$QM_ROOT/wifiwan-native.sh" ];then . "$QM_ROOT/wifiwan-native.sh";ww_ready && wifi_ready=true;fi
    available=false; [ ! -x "$esim_agent" ] || available=true
    case "$(printf '%s' "$state" | jq -r '.phase//""')" in running)
        if [ "$(( $(date +%s) - $(printf '%s' "$state" | jq -r '.updated_at//0') ))" -gt 15 ] &&
           ! ubus call service list '{"name":"qmi-esim"}' 2>/dev/null | jq -e '.["qmi-esim"].instances.worker.running==true' >/dev/null; then
            state=$(printf '%s' "$state" | jq '.+{phase:"failed",message:"The eSIM operation was interrupted. Refresh profiles before retrying."}')
        fi;;
    esac
    jq -n --argjson state "$state" --argjson info "$info" --argjson available "$available" --argjson guide "$guide" --argjson apn "$apn" --argjson modem "$modem" --argjson service "$service" --argjson wifi "$wifi_ready" \
        '{success:true,agent_available:$available,job:$state,info:$info,guide:$guide,apn:$apn,modem:$modem,service:$service,wifi_wan_ready:$wifi}'
}
# BusyBox on this firmware does not supply timeout.
esim_run() {
    local seconds pid watchdog rc
    seconds=$1; shift
    "$@" > "$QM_RUN/esim-output" 2>/dev/null & pid=$!; esim_running_pid=$pid
    ( sleep "$seconds"; kill "$pid" 2>/dev/null; sleep 2; kill -9 "$pid" 2>/dev/null ) 7>&- 8>&- 9>&- >/dev/null 2>&1 & watchdog=$!
    esim_watchdog_pid=$watchdog
    wait "$pid"; rc=$?; esim_running_pid=''
    kill "$watchdog" 2>/dev/null; wait "$watchdog" 2>/dev/null
    esim_watchdog_pid=''
    return "$rc"
}
esim_read_info() {
    esim_run 25 "$esim_agent" --esim-info || return 1
    jq -e --argjson now "$(date +%s)" 'select(type=="object" and (.error? == null) and (.success? != false)) + {read_at:$now}' "$QM_RUN/esim-output" > "$esim_info.new" || return 1
    mv "$esim_info.new" "$esim_info"
}
esim_result_ok() {
    jq -e 'type=="object" and (.error? == null) and (.success? != false)' "$QM_RUN/esim-output" >/dev/null
}
esim_modem_snapshot() {
    local slot identity service signal ipv4 ipv6 radio now i4 i6
    esim_run 15 modem2_cli sim_mgr_get_active_slot || return 1
    slot=$(sed -n 's/^Active Slot: *\[\([0-9]*\)\].*/\1/p' "$QM_RUN/esim-output")
    case "$slot" in 1|2) ;; *) slot=null;; esac
    if esim_run 15 modem2_cli get_info; then identity=$(cat "$QM_RUN/esim-output"); else identity='Unavailable'; fi
    if esim_run 15 modem2_cli get_service_info; then service=$(cat "$QM_RUN/esim-output"); else service='Unavailable'; fi
    if esim_run 15 modem2_cli get_signal; then signal=$(cat "$QM_RUN/esim-output"); else signal='Unavailable'; fi
    . "$QM_ROOT/esim-connect.sh"
    i4=$(esim_route_interface 4); i6=$(esim_route_interface 6)
    ipv4=$(esim_interface_addresses 4 "$i4")
    ipv6=$(esim_interface_addresses 6 "$i6")
    now=$(date +%s)
    radio=$(jq -ce --argjson now "$now" 'select(.timestamp!=null and .timestamp<=$now and $now-.timestamp<=15 and .platform.qmi_available==true)|{type:.network.type,nr:(.nr|{band,arfcn,pci,bandwidth,rsrp,rsrq,sinr}),lte:(.lte|{band,earfcn,pci,bandwidth,rsrp,rsrq,sinr})}' "$QM_RUN/status.json" 2>/dev/null) || radio=null
    jq -n --argjson slot "$slot" --arg identity "$identity" --arg service "$service" --arg signal "$signal" --arg ipv4 "$ipv4" --arg ipv6 "$ipv6" --argjson radio "$radio" --arg i4 "$i4" --arg i6 "$i6" --argjson now "$now" \
        '{active_slot:$slot,identity:$identity,service:$service,signal:$signal,ipv4:$ipv4,ipv6:$ipv6,ipv4_interface:$i4,ipv6_interface:$i6,radio:$radio,read_at:$now}' > "$QM_RUN/esim-modem.json.new" && mv "$QM_RUN/esim-modem.json.new" "$QM_RUN/esim-modem.json"
}
