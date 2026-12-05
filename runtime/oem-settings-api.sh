#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/network.sh"
. "$QM_ROOT/dns-native.sh"
case "${1:-}" in wifi) kind=wifi;;apn) kind=apn;;mode) kind=mode;;*) exit 1;;esac
cgi_headers;cgi_handle_options
reject(){ cgi_error oem_settings "$1";exit 0; }
job=$QM_RUN/oem-$kind-job.json
status(){
 value=$("$nd_helper" "$kind-status" 2>/dev/null) || reject 'The OEM settings service could not be read. Try Refresh.'
 printf '%s' "$value"|jq --argjson job "$(nd_json "$job")" '.+{success:true,job:$job}'
}
case "${REQUEST_METHOD:-}" in
GET)
 if [ "${QUERY_STRING:-}" = job=1 ];then nd_json "$job" | jq '{success:true,job:.}';else status;fi;;
POST)
 cgi_read_post
 native_identity_guard && nd_capable || reject 'OEM settings require the supported router and verified network helper.'
 printf '%s' "$POST_DATA"|jq -e '.confirmed==true and (.request|type)=="object"' >/dev/null || reject 'Confirm the settings change.'
 exec 9>"$QM_RUN/oem-$kind-start.lock";flock -n 9 || reject 'An OEM settings change is already starting.'
 ubus call service list "{\"name\":\"qmi-oem-$kind\"}" | jq -e --arg name "qmi-oem-$kind" '.[$name].instances.worker.running==true' >/dev/null && reject 'An OEM settings change is still running.'
 printf '%s' "$POST_DATA"|jq -c .request > "$QM_RUN/oem-$kind-pending.json" && chmod 600 "$QM_RUN/oem-$kind-pending.json" || reject 'Could not stage the settings.'
 printf '%s\n' '{"phase":"starting","message":"Applying OEM settings. Connected devices may briefly reconnect."}' > "$job"
 command=$(jq -cn --arg root "$QM_ROOT" --arg kind "$kind" '["/bin/sh",$root+"/oem-settings-worker.sh",$kind]')
 net_spawn "qmi-oem-$kind" "$command" || { rm -f "$QM_RUN/oem-$kind-pending.json";reject 'Could not start the settings change.'; }
 jq -n '{success:true,job:{phase:"starting",message:"Applying OEM settings. Connected devices may briefly reconnect."}}';;
*) cgi_method_not_allowed;;
esac
