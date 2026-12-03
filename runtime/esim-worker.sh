#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/esim-native.sh"
. "$QM_ROOT/esim-apn.sh"
. "$QM_ROOT/esim-connect.sh"
action=${1:-}
case "$action" in info|status|power|power_off|return_physical|unlock|download|enable|use|apn|proxy_check|guide_start|guide_reboot|guide_use_existing|guide_finish|guide_cancel) ;; *) exit 2;; esac
exec 9>"$QM_RUN/esim-job.lock"
n=0
until flock -n 9; do n=$((n+1)); [ "$n" -lt 30 ] || exit 1; sleep 0.1; done
message='The eSIM operation failed. Check eUICC power, unlock state and your connection, then refresh profiles.'
cleanup() { rm -f "$esim_payload" "$QM_RUN/esim-output" "$esim_info.new"; unset lpa payload; }
failed() {
    trap - EXIT HUP INT TERM
    for stopped_pid in "${esim_watchdog_pid:-}" "${esim_running_pid:-}"; do
        [ -z "$stopped_pid" ] || { kill "$stopped_pid" 2>/dev/null; wait "$stopped_pid" 2>/dev/null; }
    done
    if [ "${physical_pending_restore:-false}" = true ]; then
        if physical_restore; then message='Physical return was interrupted. The previous route was restored.'
        else message='Physical return was interrupted; restoration is unconfirmed. Check SIM status.';fi
    fi
    cleanup; esim_write failed "$action" "$message"; exit 1
}
trap failed EXIT
trap 'exit 1' HUP INT TERM
# Same order as the updater: prevent deployment and SIM/network writes mid-operation.
exec 8>"$QM_RUN/deploy.lock"; flock -n 8 || { message='A CustomGUI update is running. Try again after it finishes.'; exit 1; }
exec 7>"$QM_RUN/network-write.lock"; flock -n 7 || { message='A network or SIM change is running. Try again after it finishes.'; exit 1; }
native_identity_guard || { message='eSIM control is qualified only for FX4210 firmware 2.27.1 SVN 7.'; exit 1; }
[ -x "$esim_agent" ] || { message='The update did not install modem-agent. Reinstall the signed update.'; exit 1; }
esim_write running "$action" 'Working. Cellular data may briefly disconnect.' || exit 1
payload=$(cat "$esim_payload") || exit 1
rm -f "$esim_payload"
guided=false
if printf '%s' "$payload" | jq -e '.guided==true' >/dev/null; then
    guided=true
    esim_guide_check "$action" || { message='This action does not match the current setup step. Resume the guide from the step shown.'; exit 1; }
fi
reboot_needed=false
case "$action" in
guide_reboot)
    esim_guide_check guide_reboot || { message='A reboot is not pending in guided setup.'; exit 1; }
    message='Reboot requested. Reconnect and open SIM selection to resume at eUICC power.';;
guide_start)
    esim_guide_write unlock || exit 1
    message='Guided setup started. Verify or unlock eSIM access first.';;
guide_cancel)
    esim_guide_write idle || exit 1
    message='Guided setup closed. Completed modem changes were retained.';;
guide_use_existing)
    esim_read_info || exit 1
    jq -e '[..|objects|.profile_id? // empty]|length>0' "$esim_info" >/dev/null || { message='No installed profile was reported. Download a profile before continuing.'; exit 1; }
    message='Choose an installed profile to enable.';;
guide_finish|status)
    esim_modem_snapshot || exit 1
    if [ "$action" = guide_finish ]; then
        jq -e '.active_slot==2' "$QM_RUN/esim-modem.json" >/dev/null || { message='Select SIM 2 using the SIM controls above, wait for it to become active, then finish setup.'; exit 1; }
        esim_read_info || exit 1
        active_id=$(jq -er '.active_profile_id|select(type=="number" and .>=1 and .<=65535)' "$esim_info") || exit 1
        esim_verify_service "$active_id" || exit 1
        message="Guided setup complete. $message"
    else
        message='Modem status refreshed.'
    fi;;
apn)
    message='APN setup did not complete. Some settings may have been applied. Review APN, roaming and mobile data before retrying; the guide has not advanced.'
    esim_apply_apn || exit 1
    message='APN read-back verified. Roaming and mobile-data requests were accepted; review modem status after reconnection.';;
proxy_check)
    message='Workstation proxy is unavailable. Start the downloaded Windows helper with USB ADB connected, then retry.'
    esim_run 20 curl -q -sS -o /dev/null --proto '=https' --connect-timeout 5 --max-time 15 --noproxy '' --proxy http://127.0.0.1:8888 https://example.com/ || exit 1
    message='The workstation USB proxy reached the Internet over TLS. Keep the helper open during the download.';;
info)
    message='The eUICC is not ready. If needed, unlock once, reboot using System settings, then power on the eUICC and refresh.'
    esim_read_info || exit 1
    message='Profiles refreshed.';;
power_off)
    message='Power off eSIM has been replaced by Return to Physical. Refresh QManager and choose Slot1 or Slot2.';exit 1;;
return_physical)
    . "$QM_ROOT/physical-return.sh"
    target_slot=$(printf '%s' "$payload" | jq -er '.slot|select(.==1 or .==2)') || { message='Choose physical Slot1 or Slot2.';exit 1; }
    physical_return "$target_slot" || exit 1;;
power)
    esim_prepare || exit 1
    message='eUICC is ready on Slot2. Download a profile or choose Use eSIM.';;
use)
    profile=$(printf '%s' "$payload" | jq -er '.profile_id|select(type=="number" and .==floor and .>=1 and .<=65535)') || exit 1
    esim_use_profile "$profile" || exit 1;;
unlock)
    rm -f "$esim_info"
    esim_run 40 "$esim_agent" --esim-unlock || exit 1
    jq -e '.read_back_hex == "00"' "$QM_RUN/esim-output" >/dev/null || exit 1
    if jq -e '.already_unlocked == true' "$QM_RUN/esim-output" >/dev/null; then
        message='eSIM access was already unlocked. Power on the eUICC, then refresh profiles.'
    else
        reboot_needed=true
        message='eSIM access unlocked. Reboot once using System settings, then power on the eUICC.'
    fi;;
download)
    lpa=$(printf '%s' "$payload" | jq -er '.lpa') || exit 1
    use_after=$(printf '%s' "$payload" | jq -r '.use_after_download==true')
    download_route=$(printf '%s' "$payload" | jq -r '.download_route//"direct"')
    if [ "$download_route" = wifi ];then . "$QM_ROOT/wifiwan-native.sh";ww_ready || { message='Wi-Fi WAN is not ready. Reconnect and test it before downloading.';exit 1; };fi
    if [ "$use_after" = true ]; then
        esim_read_info || esim_prepare || exit 1
        before_ids=$(jq -c '[.profiles[]?.profile_id]' "$esim_info") || exit 1
    fi
    rm -f "$esim_info"
    unset HTTP_PROXY HTTPS_PROXY http_proxy https_proxy ALL_PROXY all_proxy
    if [ "$(printf '%s' "$payload" | jq -r '.download_route // "direct"')" = workstation ]; then
        export HTTPS_PROXY=http://127.0.0.1:8888 HTTP_PROXY=http://127.0.0.1:8888 https_proxy=http://127.0.0.1:8888 http_proxy=http://127.0.0.1:8888
        unset NO_PROXY no_proxy
    fi
    if [ "$download_route" = wifi ];then
        n=0
        until ww_ready;do n=$((n+1));[ "$n" -lt 15 ] || { message='Wi-Fi WAN has not recovered after SIM preparation. Reconnect and test it before retrying.';exit 1; };esim_write running download 'Waiting for Wi-Fi WAN after SIM preparation.';sleep 1;done
        export HTTPS_PROXY=http://127.0.0.1:8889 HTTP_PROXY=http://127.0.0.1:8889 https_proxy=http://127.0.0.1:8889 http_proxy=http://127.0.0.1:8889
        unset NO_PROXY no_proxy
    fi
    esim_run 240 "$esim_agent" --esim-download "$lpa" || exit 1
    esim_result_ok || exit 1
    unset lpa payload
    message='Profile downloaded. Refresh profiles and choose which one to enable.'
    if esim_read_info; then
        if [ "$use_after" = true ]; then
            new_profile=$(jq -er --argjson before "$before_ids" '[.profiles[]?|select(.profile_id as $id|$before|index($id)|not)|.profile_id]|select(length==1)|.[0]' "$esim_info") || { message='Download completed, but the new profile could not be identified uniquely. Choose Use eSIM from the refreshed list.'; exit 1; }
            esim_use_profile "$new_profile" || exit 1
        fi
    else message='Download completed, but profiles could not be refreshed. Refresh before using the profile.'; fi;;
enable)
    profile=$(printf '%s' "$payload" | jq -er '.profile_id') || exit 1
    esim_read_info || exit 1
    # Check the current card; never trust a stale or invented browser profile ID.
    jq -e --arg id "$profile" '[..|objects|.profile_id? // empty|tostring]|index($id)!=null' "$esim_info" >/dev/null || { message='That profile is no longer on the eUICC. Refresh profiles.'; exit 1; }
    rm -f "$esim_info"
    esim_run 40 "$esim_agent" --esim-enable "$profile" || exit 1
    esim_result_ok || exit 1
    message='Profile enabled. Allow cellular data to reconnect. Select SIM 2 above if it is not the active slot.'
    esim_read_info || message='Enable command completed. Refresh profiles to confirm the active profile after reconnection.';;
esac
if [ "$guided" = true ]; then
    case "$action" in
    unlock) if [ "$reboot_needed" = true ]; then step=reboot; else step=power; fi;;
    power) step=download;;
    download) if [ "${use_after:-false}" = true ]; then step=apn; else step=enable; fi;;
    guide_use_existing) step=enable;;
    enable|use) step=apn;;
    apn) step=finish;;
    guide_finish) step=complete;;
    *) step=;;
    esac
    [ -z "$step" ] || esim_guide_write "$step" || exit 1
fi
cleanup
esim_write complete "$action" "$message" || exit 1
trap - EXIT HUP INT TERM
if [ "$action" = guide_reboot ]; then
    sleep 2
    sync
    reboot
fi
