#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/network.sh"
. "$QM_ROOT/zerotier-native.sh"
cgi_headers;cgi_handle_options
zt_reject(){ cgi_error zerotier_request "$1";exit 0; }
case "${REQUEST_METHOD:-}" in
GET) zt_status;;
POST)
    cgi_read_post
    native_identity_guard && zt_capable || zt_reject 'ZeroTier requires the supported FX4210 firmware, a TUN device and the verified bundled client.'
    action=$(printf '%s' "$POST_DATA" | jq -er '.action|select(.=="install" or .=="start" or .=="stop" or .=="boot" or .=="join" or .=="leave" or .=="settings")') || zt_reject 'Choose a ZeroTier action.'
    printf '%s' "$POST_DATA" | jq -e '.confirmed==true' >/dev/null || zt_reject 'Confirm the ZeroTier change.'
    exec 9>"$QM_RUN/zerotier.lock";flock -n 9 || zt_reject 'Another ZeroTier action is running.'
    exec 8>"$QM_RUN/deploy.lock";zt_lock 8 || zt_reject 'A QManager update is running.'
    exec 7>"$QM_RUN/network-write.lock";zt_lock 7 || zt_reject 'A network or SIM change is running.'
    if [ "$action" != install ];then zt_installed || zt_reject 'Install ZeroTier first.';fi
    case "$action" in
    install) zt_install || zt_reject 'ZeroTier installation/start did not complete. Refresh its status before retrying.';;
    start) zt_cancel_startup;zt_start || zt_reject 'ZeroTier did not start. Another client or a port conflict may be present.';;
    stop) zt_cancel_startup;zt_stop || zt_reject 'Stopping ZeroTier or removing its access rules is unverified. Refresh status.';;
    boot)
        enabled=$(printf '%s' "$POST_DATA" | jq -er '.enabled|select(type=="boolean")|tostring') || zt_reject 'Choose whether ZeroTier starts on boot.'
        zt_save "$enabled" || zt_reject 'Could not save the startup setting.'
        [ "$enabled" != false ] || zt_cancel_startup;;
    join|leave|settings)
        network=$(printf '%s' "$POST_DATA" | jq -er '.network_id|select(type=="string" and length==16)|ascii_downcase') || zt_reject 'Enter a 16-digit hexadecimal network ID.'
        case "$network" in *[!0-9a-f]*|0000000000000000) zt_reject 'Enter a valid ZeroTier network ID.';;esac
        zt_running || zt_reject 'Start ZeroTier before changing networks.'
        case "$action" in
        join)
            if zt_rpc GET /network | jq -e --arg id "$network" 'any(.[];.id==$id)' >/dev/null;then zt_status;exit 0;fi
            zt_rpc POST "/network/$network" '{"allowManaged":true,"allowGlobal":false,"allowDefault":false,"allowDNS":false}' >/dev/null || zt_reject 'The join request failed. Refresh the network list.'
            zt_rpc GET "/network/$network" | jq -e --arg id "$network" '.id==$id' >/dev/null || zt_reject 'The join request was sent, but membership readback is unverified.';;
        leave)
            zt_rpc DELETE "/network/$network" >/dev/null || zt_reject 'Leaving the network failed. Refresh its status.'
            zt_rpc GET /network | jq -e --arg id "$network" 'all(.[];.id!=$id)' >/dev/null || zt_reject 'The leave request was sent, but removal is unverified.';;
        settings)
            body=$(printf '%s' "$POST_DATA" | jq -ce '.settings|select(type=="object" and (.allowManaged|type)=="boolean" and (.allowGlobal|type)=="boolean" and (.allowDefault|type)=="boolean" and (.allowDNS|type)=="boolean")|{allowManaged,allowGlobal,allowDefault,allowDNS}') || zt_reject 'Choose all four network permission settings.'
            zt_rpc GET "/network/$network" | jq -e --arg id "$network" '.id==$id' >/dev/null || zt_reject 'Join this network before changing its settings.'
            zt_rpc POST "/network/$network" "$body" >/dev/null || zt_reject 'Network settings were not accepted.'
            zt_rpc GET "/network/$network" | jq -e --argjson expected "$body" '{allowManaged,allowGlobal,allowDefault,allowDNS}==$expected' >/dev/null || zt_reject 'Settings may have changed, but readback did not match. Refresh before retrying.';;
        esac;;
    esac
    zt_status;;
*) cgi_method_not_allowed;;
esac
