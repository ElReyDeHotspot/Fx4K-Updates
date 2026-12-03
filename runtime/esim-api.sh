#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/esim-native.sh"
cgi_headers
cgi_handle_options
reject() { cgi_error invalid_esim_request "$1"; exit 0; }
case "${REQUEST_METHOD:-}" in
GET) esim_status;;
POST)
    cgi_read_post
    action=$(printf '%s' "$POST_DATA" | jq -er '.action|select(.=="info" or .=="status" or .=="power" or .=="return_physical" or .=="unlock" or .=="download" or .=="enable" or .=="use" or .=="apn" or .=="proxy_check" or .=="guide_start" or .=="guide_reboot" or .=="guide_use_existing" or .=="guide_finish" or .=="guide_cancel")') || reject 'Choose a supported eSIM action. Power off eSIM has been replaced by Return to Physical.'
    native_identity_guard || reject 'eSIM control supports FX4210 firmware 2.27.1 SVN 7.'
    [ -x "$esim_agent" ] || reject 'modem-agent is missing. Install the next signed CustomGUI update.'
    if [ "$action" != info ] && [ "$action" != status ] && [ "$action" != proxy_check ]; then
        printf '%s' "$POST_DATA" | jq -e '.confirmed==true' >/dev/null || reject 'Confirm this change before continuing.'
    fi
    case "$action" in
    return_physical)
        printf '%s' "$POST_DATA" | jq -e '.slot==1 or .slot==2' >/dev/null || reject 'Choose physical Slot1 or Slot2.';;
    download)
        printf '%s' "$POST_DATA" | jq -e '(.use_after_download? == null) or ((.use_after_download|type)=="boolean")' >/dev/null || reject 'Choose whether to use the profile after download.'
        proxy=$(printf '%s' "$POST_DATA" | jq -er '.download_route // "direct" | select(.=="direct" or .=="workstation" or .=="wifi")') || reject 'Choose router Internet, Wi-Fi WAN, or the workstation USB proxy.'
        if [ "$proxy" = wifi ];then . "$QM_ROOT/wifiwan-native.sh";ww_ready || reject 'Connect and verify Wi-Fi WAN before starting this download.';fi
        # jq on the device has no regex support. Check length/type here, syntax in shell.
        lpa=$(printf '%s' "$POST_DATA" | jq -er '.lpa|select(type=="string" and length>0 and length<=256 and (explode|all(.>=33 and .<=126)))') || reject 'Enter an LPA activation code without spaces or control characters.'
        case "$lpa" in
        1\$*) lpa="LPA:$lpa";;
        *\$*) ;;
        *.*) lpa="LPA:1\$$lpa\$";;
        esac
        [ "${#lpa}" -le 256 ] || reject 'Activation codes must be at most 256 characters.'
        case "$lpa" in LPA:1\$*\$*) ;; *) reject 'Use an SM-DP+ hostname or LPA:1$address$matching-ID (the ID may be blank).';; esac
        case "$lpa" in *[![:graph:]]*) reject 'Activation codes cannot contain spaces or control characters.';; esac
        parts=${lpa#LPA:1\$}; host=${parts%%\$*}; token=${parts#*\$}
        [ -n "$host" ] || reject 'The SM-DP+ address is required.'
        case "$host" in *[!A-Za-z0-9.-]*|.*|*..*|*.) reject 'Enter a valid SM-DP+ hostname.';; esac
        POST_DATA=$(printf '%s' "$POST_DATA" | jq -c --arg lpa "$lpa" '.lpa=$lpa') || reject 'Could not normalize the activation code.';;
    enable|use)
        profile=$(printf '%s' "$POST_DATA" | jq -er '.profile_id|select(type=="number" and .==floor and .>=1 and .<=65535)') || reject 'Select a valid profile.';;
    apn)
        mode=$(printf '%s' "$POST_DATA" | jq -er '.apn_mode|select(.=="auto" or .=="custom")') || reject 'Choose automatic or custom APN.'
        printf '%s' "$POST_DATA" | jq -e '(.roaming|type)=="boolean" and (.mobile_data|type)=="boolean" and ((.simbase_roam_guard // false)|type)=="boolean"' >/dev/null || reject 'Choose roaming and mobile-data settings.'
        if [ "$mode" = custom ]; then
            apn=$(printf '%s' "$POST_DATA" | jq -er '.apn|select(type=="string" and length>0 and length<=100 and (explode|all(.>=33 and .<=126)))') || reject 'Enter an APN without spaces or control characters (up to 100 characters).'
            case "$apn" in *[!A-Za-z0-9.-]*|.*|*..*|*.) reject 'Use letters, digits, dots and hyphens in the APN.';; esac
        fi
        if printf '%s' "$POST_DATA" | jq -e '.simbase_roam_guard==true' >/dev/null; then
            reject 'Preset roaming-guard changes have been removed. Choose automatic or custom APN.'
        fi;;
    esac
    exec 8>"$QM_RUN/esim-start.lock"; flock -n 8 || reject 'Another eSIM request is starting.'
    exec 9>"$QM_RUN/esim-job.lock"; flock -n 9 || reject 'An eSIM operation is already running.'
    state=$(esim_status)
    phase=$(printf '%s' "$state" | jq -r '.job.phase//""')
    at=$(printf '%s' "$state" | jq -r '.job.updated_at//0')
    if [ "$phase" = running ] && [ "$(( $(date +%s) - at ))" -lt 15 ]; then reject 'An eSIM operation is starting.'; fi
    printf '%s' "$POST_DATA" > "$esim_payload" || reject 'Could not stage the eSIM request.'
    chmod 600 "$esim_payload"
    unset POST_DATA lpa token
    esim_write running "$action" 'Starting eSIM operation.' || { rm -f "$esim_payload"; reject 'Could not save the operation state.'; }
    . "$QM_ROOT/network.sh"
    command=$(jq -cn --arg root "$QM_ROOT" --arg action "$action" '["/bin/sh",$root+"/esim-worker.sh",$action]')
    net_spawn qmi-esim "$command" || { rm -f "$esim_payload"; esim_write failed "$action" 'Could not start the eSIM worker.'; reject 'Could not start the eSIM worker.'; }
    esim_status;;
*) cgi_method_not_allowed;;
esac
