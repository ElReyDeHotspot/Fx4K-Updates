#!/bin/sh
set -eu
. "${QM_ROOT:-/data/qmanager-inseego}/native.sh"
. "$QM_ROOT/radio.sh"
run_once=${1:-}
exec 9>"$QM_RUN/poller.lock"
flock -n 9 || { [ "$run_once" != --once ] || exit 1; exit 0; }
old_total=0; old_idle=0; cycle=0; slot=null
while :; do
    next_slot=$(ubus -t 3 call sysinterface.sim get_active_slot '{}' 2>/dev/null | jq -er '.slot|select(.==1 or .==2)') || next_slot=null
    # This vendor jq can exit successfully on an empty input stream.
    # A starting/unavailable SIM service must not produce an empty --argjson.
    case "$next_slot" in 1|2) ;;*) next_slot=null;;esac
    if [ "$next_slot" != "$slot" ]; then cycle=0; fi
    slot=$next_slot
    if [ "$cycle" -eq 0 ]; then
        native_fields get_info > "$QM_RUN/info.new" && mv "$QM_RUN/info.new" "$QM_RUN/info.json" || true
        identity=$(ubus -t 3 call sysinterface.sim.slot get_all_slots_info '{}' 2>/dev/null | jq -c --argjson slot "$slot" '[.slots_info[]?|select(.slot==$slot and .sim_status==1 and .card_state==2)]|if length==1 then .[0]|{imsi,iccid,mdn} else {imsi:"",iccid:"",mdn:""} end') || identity='{"imsi":"","iccid":"","mdn":""}'
        [ -n "$identity" ] || identity='{"imsi":"","iccid":"","mdn":""}'
        if [ -f "$QM_RUN/info.json" ]; then
            jq --argjson identity "$identity" '.+$identity' "$QM_RUN/info.json" > "$QM_RUN/info.new" && mv "$QM_RUN/info.new" "$QM_RUN/info.json" || true
        fi
        native_fields sim_get_status > "$QM_RUN/sim.new" && mv "$QM_RUN/sim.new" "$QM_RUN/sim.json" || true
        if lte=$(native_band_list get_supported_band_list) && nr=$(native_band_list get_supported_nr5g_band_list); then
            jq -n --argjson lte "$lte" --argjson nr "$nr" '{lte:$lte,nr:$nr}' > "$QM_RUN/supported.new"
            mv "$QM_RUN/supported.new" "$QM_RUN/supported.json"
        fi
    fi
    signal=$(native_fields get_signal || printf '{}')
    five=$(native_fields get_5g_status || printf '{}')
    info=$(cat "$QM_RUN/info.json" 2>/dev/null || printf '{}')
    sim=$(cat "$QM_RUN/sim.json" 2>/dev/null || printf '{}')
    supported=$(cat "$QM_RUN/supported.json" 2>/dev/null || printf '{}')
    radio=$(native_radio_snapshot "$slot" "$info" || printf '{"available":false,"diagnostics":{"provider":"unavailable"}}')
    set -- $(awk '/^cpu / {t=0;for(i=2;i<=9;i++)t+=$i;print t,$5+$6;exit}' /proc/stat)
    current_total=$1; current_idle=$2
    cpu=$(awk -v total="$current_total" -v idle="$current_idle" -v oldt="$old_total" -v oldi="$old_idle" 'BEGIN{d=total-oldt;if(oldt>0&&d>0)printf "%.1f",100*(d-idle+oldi)/d;else print 0}')
    old_total=$current_total; old_idle=$current_idle
    set -- $(awk '/MemTotal:/{t=$2}/MemAvailable:/{a=$2}END{printf "%.2f %.2f",(t-a)/1024,t/1024}' /proc/meminfo)
    used=$1; total=$2
    uptime=$(cut -d. -f1 /proc/uptime)
    wan4=$(ip -o -4 addr show | awk '$2~/^rmnet/{print $4;exit}' | cut -d/ -f1)
    wan6=$(ip -o -6 addr show scope global | awk '$2~/^rmnet/{print $4;exit}' | cut -d/ -f1)
    if jq -n --argjson now "$(date +%s)" --argjson uptime "$uptime" --argjson cpu "$cpu" --argjson used "$used" --argjson total "$total" \
      --argjson signal "$signal" --argjson five "$five" --argjson info "$info" --argjson sim "$sim" --argjson supported "$supported" --argjson slot "$slot" \
      --arg wan4 "$wan4" --arg wan6 "$wan6" -f "$QM_ROOT/status.jq" > "$QM_RUN/status-base.new" && \
      jq --argjson radio "$radio" --argjson five "$five" -f "$QM_ROOT/radio-merge.jq" "$QM_RUN/status-base.new" > "$QM_RUN/status.new"; then
        mv "$QM_RUN/status.new" "$QM_RUN/status.json"
        jq -cM 'select(.modem_reachable) | {timestamp,network_type:.network.type,rsrp:(if .network.type=="5G-SA" then .nr.rsrp else .lte.rsrp end),rsrq:(if .network.type=="5G-SA" then .nr.rsrq else .lte.rsrq end),sinr:(if .network.type=="5G-SA" then .nr.sinr else .lte.sinr end),lte:{rsrp:.lte.rsrp,rsrq:.lte.rsrq,sinr:.lte.sinr},nr:{rsrp:.nr.rsrp,rsrq:.nr.rsrq,sinr:.nr.sinr}}' "$QM_RUN/status.json" >> "$QM_RUN/serving-history.ndjson"
        tail -n 450 "$QM_RUN/serving-history.ndjson" > "$QM_RUN/history.new"
        mv "$QM_RUN/history.new" "$QM_RUN/serving-history.ndjson"
    fi
    cycle=$(((cycle+1)%15))
    [ "$run_once" != --once ] || exit 0
    sleep 4
done
