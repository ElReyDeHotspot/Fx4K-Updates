#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/sim-native.sh"
cgi_headers
cgi_handle_options
case "${REQUEST_METHOD:-}" in
GET)
    case "${QUERY_STRING:-}" in
    view=policy) sim_native_policy || cgi_error sim_unavailable 'Could not read automatic-switch policy.';;
    ''|view=status) sim_native_status || cgi_error sim_unavailable 'Could not read SIM settings.';;
    *) cgi_error invalid_view 'Unknown SIM view.';;
    esac;;
POST)
    cgi_read_post
    native_identity_guard || { cgi_error unsupported_device 'Unsupported Inseego firmware.'; exit 0; }
    exec 9>"$QM_RUN/deploy.lock"
    flock -n 9 || { cgi_error sim_busy 'A CustomGUI update is running.'; exit 0; }
    exec 7>"$QM_RUN/network-write.lock"
    flock -n 7 || { cgi_error sim_busy 'A network or eSIM operation is running.'; exit 0; }
    exec 8>"$QM_RUN/sim-selection.lock"
    flock -n 8 || { cgi_error sim_busy 'Another SIM setting is being applied.'; exit 0; }
    action=$(printf '%s' "$POST_DATA" | jq -er '.action|select(type=="string")') || action=''
    case "$action" in
    select)
        slot=$(printf '%s' "$POST_DATA" | jq -er '.slot|select(type=="number" and (.==1 or .==2))') || { cgi_error invalid_slot 'Choose SIM 1 or SIM 2.'; exit 0; }
        sim_native_switch "$slot";;
    mode)
        mode=$(printf '%s' "$POST_DATA" | jq -er '.mode|select(.=="manual" or .=="auto_select" or .=="auto_switch")') || { cgi_error invalid_mode 'Choose a SIM selection mode.'; exit 0; }
        sim_native_mode "$mode";;
    boot_config)
        config=$(printf '%s' "$POST_DATA" | jq -ce '.config|select(type=="object")|select(.selectionCriteria=="DL" or .selectionCriteria=="UL" or .selectionCriteria=="DLUL")|select(all(.ulMinSpeed,.dlMinSpeed;type=="number" and .>=1 and .<=2500))|select(all(.moveToSecondSim,.onlyThresholdMeets,.deactivateUnselectedSim,.sim1Enabled,.sim2Enabled;.==0 or .==1))|select(.sim1Enabled+.sim2Enabled>0)|{selectionCriteria,ulMinSpeed,dlMinSpeed,moveToSecondSim,onlyThresholdMeets,deactivateUnselectedSim,sim1Enabled,sim2Enabled}') || { cgi_error invalid_config 'Choose valid criteria, speeds from 1 to 2500 Mbps, and at least one SIM.'; exit 0; }
        state=$(sim_native_status) || { cgi_error sim_unavailable 'Could not read SIM status.'; exit 0; }
        printf '%s' "$state" | jq -e '.switching==false' >/dev/null || { cgi_error sim_busy 'Wait for the current switch to finish.'; exit 0; }
        sim_native_boot_config "$config";;
    *) cgi_error invalid_action 'Unknown SIM action.';;
    esac;;
*) cgi_method_not_allowed;;
esac
