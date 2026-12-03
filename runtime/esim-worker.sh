#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/esim-native.sh"
action=${1:-}
case "$action" in info|power|unlock|download|enable) ;; *) exit 2;; esac
exec 9>"$QM_RUN/esim-job.lock"
n=0
until flock -n 9; do n=$((n+1)); [ "$n" -lt 30 ] || exit 1; sleep 0.1; done
message='The eSIM operation failed. Check eUICC power, unlock state and your connection, then refresh profiles.'
cleanup() { rm -f "$esim_payload" "$QM_RUN/esim-output" "$esim_info.new"; unset lpa payload; }
failed() { trap - EXIT HUP INT TERM; cleanup; esim_write failed "$action" "$message"; exit 1; }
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
case "$action" in
info)
    message='The eUICC is not ready. If needed, unlock once, reboot using System settings, then power on the eUICC and refresh.'
    esim_read_info || exit 1
    message='Profiles refreshed.';;
power)
    rm -f "$esim_info"
    nwcli qmi_idl uim_enable_esim 0 >/dev/null 2>&1 || exit 1
    sleep 4
    nwcli qmi_idl uim_enable_esim 1 >/dev/null 2>&1 || exit 1
    n=0
    until esim_read_info && jq -e '.isdr_direct_ready == true' "$esim_info" >/dev/null; do
        n=$((n+1)); [ "$n" -lt 8 ] || exit 1; sleep 8
    done
    message='eUICC is powered and ready. Power must be enabled again after each reboot.';;
unlock)
    rm -f "$esim_info"
    esim_run 40 "$esim_agent" --esim-unlock || exit 1
    jq -e '.read_back_hex == "00"' "$QM_RUN/esim-output" >/dev/null || exit 1
    if jq -e '.already_unlocked == true' "$QM_RUN/esim-output" >/dev/null; then
        message='eSIM access was already unlocked. Power on the eUICC, then refresh profiles.'
    else
        message='eSIM access unlocked. Reboot once using System settings, then power on the eUICC.'
    fi;;
download)
    lpa=$(printf '%s' "$payload" | jq -er '.lpa') || exit 1
    rm -f "$esim_info"
    # No workstation proxy is assumed: download through the router Internet connection.
    unset HTTP_PROXY HTTPS_PROXY http_proxy https_proxy
    esim_run 240 "$esim_agent" --esim-download "$lpa" || exit 1
    esim_result_ok || exit 1
    unset lpa payload
    message='Profile downloaded. Refresh profiles and choose which one to enable.'
    esim_read_info || message='Download completed, but profiles could not be refreshed. Refresh before enabling a profile.';;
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
cleanup
esim_write complete "$action" "$message" || exit 1
trap - EXIT HUP INT TERM
