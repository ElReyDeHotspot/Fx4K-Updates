#!/bin/sh
# Match the native API used by FX4200-eSIM-APP; never interpolate APNs into JSON.
esim_ubus() {
    local value
    value=$(ubus call "$1" "$2" "$3" 2>/dev/null) || return 1
    [ -z "$value" ] || printf '%s' "$value" | jq -e 'type=="object" and (.error? == null) and (.success? != false)' >/dev/null
}
esim_apply_apn() {
    local mode apn roaming data guard request features result
    mode=$(printf '%s' "$payload" | jq -r '.apn_mode')
    roaming=$(printf '%s' "$payload" | jq -r 'if .roaming then 1 else 0 end')
    data=$(printf '%s' "$payload" | jq -r 'if .mobile_data then 1 else 0 end')
    guard=$(printf '%s' "$payload" | jq -r '.simbase_roam_guard // false')
    case "$mode" in
    auto) features='{"auto_apn":1,"custom_apn":0,"dynamic_apn":0}'; apn='';;
    simbase|custom)
        if [ "$mode" = simbase ]; then apn=simbase.us; else apn=$(printf '%s' "$payload" | jq -r '.apn'); fi
        features='{"auto_apn":0,"custom_apn":1,"dynamic_apn":0}'
        request=$(jq -cn --arg apn "$apn" '{type:0,index:1,name:"QManager eSIM",apn:$apn,username:"",password:"",auth_type:0,pdp_type:3}') || return 1
        esim_ubus sysinterface.modem set_profile "$request" || return 1;;
    *) return 1;;
    esac
    esim_ubus sysinterface.modem set_apn_feature_enabled "$features" || return 1
    result=$(ubus call sysinterface.modem get_apn_feature_enabled '{}' 2>/dev/null) || return 1
    printf '%s' "$result" | jq -e --argjson expected "$features" '[..|objects|select(.auto_apn==$expected.auto_apn and .custom_apn==$expected.custom_apn and .dynamic_apn==$expected.dynamic_apn)]|length>0' >/dev/null || return 1
    if [ "$mode" != auto ]; then
        result=$(ubus call sysinterface.modem get_profile '{"type":0,"index":1}' 2>/dev/null) || return 1
        printf '%s' "$result" | jq -e --arg apn "$apn" '[..|objects|select(.apn==$apn)]|length>0' >/dev/null || return 1
    fi
    esim_ubus sysinterface.modem.roaming set_enabled "{\"enabled\":$roaming}" || return 1
    esim_ubus sysinterface.modem.cellulardata set_enabled "{\"enabled\":$data}" || return 1
    if [ "$guard" = true ]; then
        # Explicit opt-in to the same eight-value Simbase preset as the Windows app.
        result=$(modem2_cli get_roam_guard_settings 2>/dev/null) || return 1
        if printf '%s' "$result" | grep -q 'International_roam_enabled:\[0\]'; then
            printf '1\n0\n0\n0\n1\n0\n0\n0\n' | modem2_cli set_roam_guard_settings >/dev/null 2>&1 || return 1
        fi
        modem2_cli get_roam_guard_settings 2>/dev/null | grep -q 'International_roam_enabled:\[1\]' || return 1
    fi
    uci set network.wan.defaultroute=1 && uci commit network || return 1
    # Same native network rescan as the eSIM app. A failure is reported, not hidden.
    esim_ubus sysinterface.modem.mns start_scan '{}' || return 1
    jq -n --arg mode "$mode" --arg apn "$apn" --argjson roaming "$roaming" --argjson data "$data" --argjson guard "$guard" \
        '{mode:$mode,apn:$apn,roaming_requested:($roaming==1),mobile_data_requested:($data==1),simbase_roam_guard:$guard,apn_readback_verified:true}' > "$QM_RUN/esim-apn.json.new" && mv "$QM_RUN/esim-apn.json.new" "$QM_RUN/esim-apn.json"
}
