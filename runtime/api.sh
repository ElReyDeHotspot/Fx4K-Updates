#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
cgi_headers
cgi_handle_options
failure() { cgi_error "inseego_unsupported" "$1"; exit 0; }
case "${REQUEST_METHOD:-}" in
GET)
 case "${QUERY_STRING:-}" in
 view=history)
    if [ -f "$QM_RUN/serving-history.ndjson" ]; then jq -s '{success:true,samples:.}' "$QM_RUN/serving-history.ndjson"; else echo '{"success":true,"samples":[]}'; fi
    ;;
 view=bands)
    value=$(sh "$QM_ROOT/bands/control.sh" status 2>/dev/null) || failure 'Native band read failed'
    printf '%s\n' "$value" | jq -Rn 'reduce inputs as $line ({success:true}; ($line|split("=")) as $p | if ($p|length)>=2 then .[$p[0]]=($p[1:]|join("=")) else . end)'
    ;;
 view=ttl)
    . "$QM_ROOT/ttl-state.sh"
    ttl_read_state || failure 'Could not read TTL / HL state'
    ;;
 view=status|view=capabilities|'')
    [ -f "$QM_RUN/status.json" ] || failure 'Native collector is initializing'
    jq '{success:true,status:.,supported:["dashboard","identity","sim","serving_signal","band_lists","verified_band_selection","ttl_hl","read_only_at","traffic_engine","tailscale","zerotier","browser_ssh_terminal","htb_fq_codel_sqm","bufferbloat_test","sqm_smart_tune","continuous_smart_sqm","wan_bonding_speedify","reboot_recorder","battery_status","qualcomm_carrier_information","full_nr_arfcn","radio_temperature","native_imei_repair","measured_neighbor_cells","carrier_network_scan","native_sim_selection","native_auto_sim_switch","native_boot_sim_selection","nr_secondary_frequencies","signed_updates","automatic_signed_qmanager_updates","live_traffic","traffic_blocklist","native_esim_management","native_apn_roaming","workstation_esim_proxy","guided_esim_setup"],unavailable:["Quectel tower/frequency locking","Quectel MBN/FPLMN","carrier unlock","SMS write API","IP passthrough","other VPN automation","watchdog recovery","per-antenna metrics","NR secondary-carrier signal"]}' "$QM_RUN/status.json"
    ;;
 *) failure 'Unknown Inseego view';;
 esac
 ;;
POST)
 case "${CONTENT_LENGTH:-}" in ''|*[!0-9]*) failure 'Invalid request length';; esac
 [ "$CONTENT_LENGTH" -le 4096 ] || failure 'Request too large'
 cgi_read_post
 action=$(printf '%s' "$POST_DATA" | jq -er '.action|select(type=="string")') || failure 'Invalid JSON action'
 case "$action" in
 at_read)
    command=$(printf '%s' "$POST_DATA" | jq -er '.command|select(type=="string")') || failure 'Missing command'
    case "$command" in ATI|ATI1|AT+CGMI|AT+CGMM|AT+CGMR|AT+CGSN|AT+CIMI|AT+CSQ|AT+CESQ|AT+COPS\?|AT+CREG\?|AT+CEREG\?|AT+CGREG\?|AT+CPIN\?|AT+CGATT\?|AT+CGDCONT\?|AT+CGCONTRDP) ;; *) failure 'This terminal accepts only documented read-only queries. Use the Offline Tool for device writes.';; esac
    exec 7>"$QM_RUN/at.lock"; flock -n 7 || failure 'Another AT request is active'
    output=$(read_atcmd "$command" 2>&1) || failure 'Native AT query failed'
    jq -n --arg output "$output" '{success:true,output:$output}'
    ;;
 band)
    native_identity_guard || failure 'Band changes are qualified only for FX4210 2.27.1 SVN 7'
    profile=$(printf '%s' "$POST_DATA" | jq -er '.profile|select(.=="lte" or .=="nsa" or .=="sa")') || failure 'Invalid profile'
    mode=$(printf '%s' "$POST_DATA" | jq -er '.mode|select(.=="apply")') || failure 'Use direct band apply'
    selection=$(printf '%s' "$POST_DATA" | jq -er '.bands | select(type=="array" and length>0 and length<=256) | if all(.[];type=="number" and .==floor and .>0 and .<=1024) then map(tostring)|join(",") else error("Invalid bands") end') || failure 'Select at least one valid band'
    . "$QM_ROOT/band-direct.sh"
    output=$(direct_band_apply "$profile" "$selection" 2>&1) || failure "$output"
    printf '%s\n' "$output"
    ;;
 ttl|ttl_remove)
    ttl=$(printf '%s' "$POST_DATA" | jq -er '.ttl//0|select(type=="number" and .==floor and .>=0 and .<=255)') || failure 'Invalid TTL'
    hl=$(printf '%s' "$POST_DATA" | jq -er '.hl//0|select(type=="number" and .==floor and .>=0 and .<=255)') || failure 'Invalid HL'
    persistent=1
    mode=apply; [ "$action" != ttl_remove ] || mode=remove
    output=$(sh "$QM_ROOT/ttl.sh" "$mode" "$ttl" "$hl" "$persistent" 2>&1) || failure "$output"
    jq -n --arg message "$output" '{success:true,message:$message}'
    ;;
 *) failure 'This action has no validated Inseego implementation';;
 esac
 ;;
*) cgi_method_not_allowed;;
esac
