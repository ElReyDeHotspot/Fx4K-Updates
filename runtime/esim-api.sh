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
    action=$(printf '%s' "$POST_DATA" | jq -er '.action|select(.=="info" or .=="power" or .=="unlock" or .=="download" or .=="enable")') || reject 'Choose a supported eSIM action.'
    native_identity_guard || reject 'eSIM control supports FX4210 firmware 2.27.1 SVN 7.'
    [ -x "$esim_agent" ] || reject 'modem-agent is missing. Install the next signed CustomGUI update.'
    if [ "$action" != info ]; then
        printf '%s' "$POST_DATA" | jq -e '.confirmed==true' >/dev/null || reject 'Confirm this change before continuing.'
    fi
    case "$action" in
    download)
        # jq on the device has no regex support. Check length/type here, syntax in shell.
        lpa=$(printf '%s' "$POST_DATA" | jq -er '.lpa|select(type=="string" and length>0 and length<=1024 and (explode|all(.>=33 and .<=126)))') || reject 'Enter an LPA activation code without spaces or control characters.'
        case "$lpa" in LPA:1\$*\$*) ;; *) reject 'Use LPA:1$smdp-address$activation-code.';; esac
        case "$lpa" in *[![:graph:]]*) reject 'Activation codes cannot contain spaces or control characters.';; esac
        parts=${lpa#LPA:1\$}; host=${parts%%\$*}; token=${parts#*\$}
        [ -n "$host" ] && [ -n "$token" ] || reject 'The SM-DP+ address and activation code are required.'
        case "$host" in *[!A-Za-z0-9.-]*|.*|*..*|*.) reject 'Enter a valid SM-DP+ hostname.';; esac;;
    enable)
        profile=$(printf '%s' "$POST_DATA" | jq -er '.profile_id|select(type=="number" and .==floor and .>=1 and .<=65535)') || reject 'Select a valid profile.';;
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
