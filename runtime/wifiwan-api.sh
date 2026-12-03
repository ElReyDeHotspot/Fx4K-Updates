#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/wifiwan-native.sh"
cgi_headers;cgi_handle_options
ww_reject(){ cgi_error wifi_wan_request "$1";exit 0; }
case "${REQUEST_METHOD:-}" in
GET) ww_status;;
POST)
    cgi_read_post
    native_identity_guard && ww_capable || ww_reject 'Wi-Fi WAN supports FX4210 firmware 2.27.1 SVN 7 with the required tools installed.'
    action=$(printf '%s' "$POST_DATA" | jq -er '.action|select(.=="scan" or .=="connect" or .=="disconnect" or .=="test")') || ww_reject 'Choose a Wi-Fi WAN action.'
    exec 9>"$QM_RUN/wifi-wan-start.lock";flock -n 9 || ww_reject 'Another Wi-Fi WAN request is starting.'
    exec 8>"$QM_RUN/deploy.lock";flock -n 8 || ww_reject 'A QManager update is running.'
    exec 7>"$QM_RUN/network-write.lock";flock -n 7 || ww_reject 'A network or eSIM operation is running. Wait for it to finish.'
    case "$action" in
    scan) ww_scan || ww_reject 'The Wi-Fi scan did not complete. Try again.';ww_status;exit 0;;
    test)
        ww_ready || ww_reject 'Connect Wi-Fi WAN before testing it.'
        if curl -q -4 --noproxy '' --proxy http://127.0.0.1:8889 --proto '=https' -fsS -o /dev/null --connect-timeout 5 --max-time 12 https://example.com/;then
            ww_write online 'Wi-Fi Internet test passed.' "$(jq -r .ipv4 "$ww_state")"
        else ww_write failed 'Wi-Fi is connected, but its Internet test failed.' "$(jq -r .ipv4 "$ww_state")";fi
        ww_status;exit 0;;
    esac
    printf '%s' "$POST_DATA" | jq -e '.confirmed==true' >/dev/null || ww_reject 'Confirm this Wi-Fi change.'
    if [ "$action" = disconnect ] && [ ! -f "$ww_config" ];then ww_write disconnected 'Wi-Fi WAN is not configured.';ww_status;exit 0;fi
    if [ "$action" = connect ];then
        if ip link show qmwan0 >/dev/null 2>&1 && [ ! -f "$QM_RUN/wifi-wan-interface-owned" ];then ww_reject 'Another service owns the qmwan0 interface. No settings were changed.';fi
        ssid=$(printf '%s' "$POST_DATA" | jq -er '.ssid|select(type=="string" and length>=1 and length<=32 and (explode|all(.>=32 and .!=127)))') || ww_reject 'Enter a Wi-Fi name of 1–32 bytes without control characters.'
        [ "$(printf '%s' "$ssid" | wc -c)" -le 32 ] || ww_reject 'The Wi-Fi name is longer than 32 bytes.'
        for own in profile1 profile2 profile3 profile4; do
            [ "$ssid" != "$(uci -q get wireless.$own.ssid)" ] || ww_reject 'Choose an upstream network, not this router’s own Wi-Fi.'
        done
        if printf '%s' "$POST_DATA" | jq -e '.password==""' >/dev/null && [ "$ssid" = "$(jq -r .ssid "$ww_config" 2>/dev/null)" ];then
            psk=$(jq -er '.psk' "$ww_config") || ww_reject 'Enter the Wi-Fi password.'
        else
            printf '%s' "$POST_DATA" | jq -e '.password|select(type=="string" and length>=8 and length<=64 and (explode|all(.>=32 and .<=126)))' >/dev/null || ww_reject 'Use a WPA2 password of 8–63 ASCII characters, or a 64-digit hexadecimal key.'
            psk=$(printf '%s' "$POST_DATA" | jq -r '.ssid,.password' | "$QM_ROOT/bin/wifi-psk") || ww_reject 'The Wi-Fi name or WPA2 password is invalid.'
        fi
        [ "${#psk}" = 64 ] || ww_reject 'Could not derive the WPA2 key.'
        case "$psk" in *[!0-9a-f]*) ww_reject 'Invalid saved WPA2 key.';; esac
    fi
    # Stop only our monitor before changing its saved profile or removing the interface.
    ubus call service delete '{"name":"qmi-wifiwan"}' >/dev/null 2>&1 || true
    n=0
    while [ -f "$QM_RUN/wifi-wan-worker.pid" ];do
        pid=$(cat "$QM_RUN/wifi-wan-worker.pid")
        case "$pid" in ''|*[!0-9]*) rm -f "$QM_RUN/wifi-wan-worker.pid";break;; esac
        kill -0 "$pid" 2>/dev/null || { rm -f "$QM_RUN/wifi-wan-worker.pid";break; }
        n=$((n+1));[ "$n" -lt 200 ] || ww_reject 'Previous Wi-Fi operation has not stopped yet.';sleep 0.1
    done
    if [ "$action" = disconnect ];then
        ww_disable_runtime || ww_reject 'Wi-Fi disconnected, but restoring the previous settings is unconfirmed.'
        if [ -s "$ww_config" ];then jq '.enabled=false' "$ww_config" > "$ww_config.new" && mv "$ww_config.new" "$ww_config";fi
        ww_write disconnected 'Wi-Fi WAN disconnected. Previous WAN priorities restored.'
        ww_status;exit 0
    fi
    jq -n --arg ssid "$ssid" --arg psk "$psk" '{enabled:true,ssid:$ssid,psk:$psk}' > "$ww_request" || ww_reject 'Could not stage Wi-Fi configuration.'
    chmod 600 "$ww_request";unset POST_DATA psk
    ww_write starting 'Preparing Wi-Fi WAN. The 5 GHz network may briefly reconnect.'
    . "$QM_ROOT/network.sh"
    command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/wifiwan-worker.sh","connect"]')
    net_spawn qmi-wifiwan "$command" || ww_reject 'Could not start Wi-Fi WAN.'
    ww_status;;
*) cgi_method_not_allowed;;
esac
