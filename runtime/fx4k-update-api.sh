#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/fx4k-update-native.sh"
cgi_headers
cgi_handle_options
case "${REQUEST_METHOD:-}" in
GET) fx4k_status ;;
POST)
    cgi_read_post
    action=$(printf '%s' "$POST_DATA" | jq -er '.action|select(.=="check" or .=="install" or .=="auto")') || { cgi_error invalid_action 'Choose Check for updates or Update QManager.'; exit 0; }
    native_identity_guard || { cgi_error unsupported_device 'This update supports FX4210 firmware 2.27.1 SVN 7.'; exit 0; }
    [ -s "$fx4k_release" ] && [ -x "$fx4k_client" ] || { cgi_error not_enrolled 'Enroll this box in Fx4K Updates first.'; exit 0; }
    if [ "$action" = auto ];then
        printf '%s' "$POST_DATA" | jq -e '.confirmed==true' >/dev/null || { cgi_error confirmation_required 'Confirm the automatic QManager update preference.';exit 0; }
        enabled=$(printf '%s' "$POST_DATA" | jq -er '.enabled|select(type=="boolean")|tostring') || { cgi_error invalid_preference 'Choose automatic QManager updates ON or OFF.';exit 0; }
        hours=$(printf '%s' "$POST_DATA" | jq -er '.interval_hours|select(.==24 or .==72 or .==168)') || { cgi_error invalid_interval 'Choose every day, every 3 days or every week.';exit 0; }
        exec 7>"$QM_RUN/fx4k-auto-config.lock";flock -n 7 || { cgi_error update_busy 'An update preference is being saved.';exit 0; }
        fx4k_auto_save "$enabled" "$hours" && fx4k_auto_bind || { cgi_error update_failed 'Could not apply the automatic update preference.';exit 0; }
        fx4k_status;exit 0
    fi
    exec 8>"$QM_RUN/fx4k-update-start.lock"
    flock -n 8 || { cgi_error update_busy 'An update request is already starting.'; exit 0; }
    exec 9>"$QM_RUN/fx4k-update-job.lock"
    flock -n 9 || { cgi_error update_busy 'A QManager update operation is already running.'; exit 0; }
    # Reserve the gap between the CGI response and the procd worker acquiring its lock.
    phase=$(jq -r '.phase//""' "$fx4k_state" 2>/dev/null || true)
    at=$(jq -r '.updated_at//0' "$fx4k_state" 2>/dev/null || echo 0)
    case "$phase" in checking|installing)
        [ "$(( $(date +%s) - at ))" -ge 15 ] || { cgi_error update_busy 'A QManager update operation is already starting.'; exit 0; };;
    esac
    published=$(jq -r '.published_version//""' "$fx4k_state" 2>/dev/null || true)
    phase=checking; [ "$action" != install ] || phase=installing
    fx4k_write "$phase" "$action" "$published" '' || { cgi_error update_failed 'Could not start the update.'; exit 0; }
    . "$QM_ROOT/network.sh"
    command=$(jq -cn --arg root "$QM_ROOT" --arg action "$action" '["/bin/sh",$root+"/fx4k-update-worker.sh",$action]')
    net_spawn qmi-fx4k-update "$command" || { fx4k_write failed "$action" "$published" 'Could not start the update worker.'; cgi_error update_failed 'Could not start the update worker.'; exit 0; }
    fx4k_status
    ;;
*) cgi_method_not_allowed;;
esac
