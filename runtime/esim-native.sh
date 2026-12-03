#!/bin/sh
# Private job state; activation codes are never included in status or logs.
esim_agent=$QM_ROOT/bin/modem-agent
esim_state=$QM_RUN/esim-status.json
esim_info=$QM_RUN/esim-info.json
esim_payload=$QM_RUN/esim-request.json
esim_write() {
    jq -n --arg phase "$1" --arg action "$2" --arg message "$3" --argjson at "$(date +%s)" \
        '{phase:$phase,action:$action,message:$message,updated_at:$at}' > "$esim_state.new" && mv "$esim_state.new" "$esim_state"
}
esim_status() {
    local state info available
    state=$(cat "$esim_state" 2>/dev/null) || state='{}'
    info=$(cat "$esim_info" 2>/dev/null) || info=null
    available=false; [ ! -x "$esim_agent" ] || available=true
    case "$(printf '%s' "$state" | jq -r '.phase//""')" in running)
        if [ "$(( $(date +%s) - $(printf '%s' "$state" | jq -r '.updated_at//0') ))" -gt 15 ] &&
           ! ubus call service list '{"name":"qmi-esim"}' 2>/dev/null | jq -e '.["qmi-esim"].instances.worker.running==true' >/dev/null; then
            state=$(printf '%s' "$state" | jq '.+{phase:"failed",message:"The eSIM operation was interrupted. Refresh profiles before retrying."}')
        fi;;
    esac
    jq -n --argjson state "$state" --argjson info "$info" --argjson available "$available" \
        '{success:true,agent_available:$available,job:$state,info:$info}'
}
# BusyBox on this firmware does not supply timeout.
esim_run() {
    local seconds pid watchdog rc
    seconds=$1; shift
    "$@" > "$QM_RUN/esim-output" 2>/dev/null & pid=$!
    ( sleep "$seconds"; kill "$pid" 2>/dev/null; sleep 2; kill -9 "$pid" 2>/dev/null ) 7>&- 8>&- 9>&- >/dev/null 2>&1 & watchdog=$!
    wait "$pid"; rc=$?
    kill "$watchdog" 2>/dev/null; wait "$watchdog" 2>/dev/null
    return "$rc"
}
esim_read_info() {
    esim_run 25 "$esim_agent" --esim-info || return 1
    jq -e 'select(type=="object" and (.error? == null) and (.success? != false))' "$QM_RUN/esim-output" > "$esim_info.new" || return 1
    mv "$esim_info.new" "$esim_info"
}
esim_result_ok() {
    jq -e 'type=="object" and (.error? == null) and (.success? != false)' "$QM_RUN/esim-output" >/dev/null
}
