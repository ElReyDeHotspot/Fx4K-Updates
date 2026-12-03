#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/firmware-ota-native.sh"
cgi_headers;cgi_handle_options
ota_reject(){ cgi_error firmware_ota "$1";exit 0; }
case "${REQUEST_METHOD:-}" in
GET) ota_status;;
POST)
    cgi_read_post
    action=$(printf '%s' "$POST_DATA" | jq -er '.action|select(.=="block" or .=="allow")') || ota_reject 'Choose Block or Allow firmware OTA.'
    printf '%s' "$POST_DATA" | jq -e '.confirmed==true' >/dev/null || ota_reject 'Confirm the firmware OTA change.'
    ota_capable || ota_reject 'Firmware OTA control is unavailable or its server configuration has an unknown override.'
    exec 8>"$QM_RUN/firmware-ota-start.lock";flock -n 8 || ota_reject 'Another firmware OTA request is starting.'
    exec 9>"$QM_RUN/firmware-ota-job.lock";flock -n 9 || ota_reject 'A firmware OTA operation is running.'
    phase=$(jq -r '.phase//""' "$ota_job" 2>/dev/null);at=$(jq -r '.updated_at//0' "$ota_job" 2>/dev/null || echo 0)
    case "$phase" in starting|running) [ "$(( $(date +%s)-at ))" -ge 15 ] || ota_reject 'A firmware OTA operation is starting.';;esac
    ota_write starting "$action" 'Starting firmware OTA control.' || ota_reject 'Could not start firmware OTA control.'
    . "$QM_ROOT/network.sh"
    command=$(jq -cn --arg root "$QM_ROOT" --arg action "$action" '["/bin/sh",$root+"/firmware-ota-worker.sh",$action]')
    net_spawn qmi-firmware-ota "$command" || { ota_write failed "$action" 'Could not start firmware OTA control.';ota_reject 'Could not start firmware OTA control.'; }
    ota_status;;
*) cgi_method_not_allowed;;
esac
