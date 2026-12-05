#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/network.sh"
. "$QM_ROOT/dns-native.sh"
cgi_headers;cgi_handle_options
reject(){ cgi_error manual_dns "$1";exit 0; }
case "${REQUEST_METHOD:-}" in
GET) nd_status;;
POST)
 cgi_read_post
 native_identity_guard && nd_capable || reject 'Manual DNS requires the supported router and verified network helper.'
 action=$(printf '%s' "$POST_DATA" | jq -er '.action|select(.=="apply" or .=="test")') || reject 'Choose Apply or Test DNS.'
 config=$(printf '%s' "$POST_DATA" | jq -c .config | nd_validate) || reject 'Use valid IPv4/IPv6 DNS addresses or a listed preset.'
 if [ "$action" = test ];then
  if [ "$(printf '%s' "$config"|jq -r .mode)" = carrier ];then config=$(nd_auto|jq '{schema:1,mode:"manual",ipv4:[.[]|select(contains(":")|not)],ipv6:[.[]|select(contains(":"))],redirect:false}') || reject 'Carrier DNS is not available.';fi
  checks=$(printf '%s' "$config" | "$nd_helper" dns-test) || reject 'DNS test could not run.';jq -n --argjson checks "$checks" '{success:true,checks:$checks}';exit 0
 fi
 printf '%s' "$POST_DATA" | jq -e '.confirmed==true' >/dev/null || reject 'Confirm the DNS change.'
 exec 9>"$QM_RUN/manual-dns-start.lock";flock -n 9 || reject 'A DNS change is already starting.'
 ubus call service list '{"name":"qmi-manual-dns"}' | jq -e '.["qmi-manual-dns"].instances.worker.running==true' >/dev/null && reject 'A DNS change is running.'
 printf '%s\n' "$config" > "$QM_RUN/manual-dns-pending.json" && chmod 600 "$QM_RUN/manual-dns-pending.json" || reject 'Could not stage DNS settings.'
 nd_write starting 'Starting DNS change.';command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/dns-worker.sh"]')
 net_spawn qmi-manual-dns "$command" || reject 'Could not start DNS change.';nd_status;;
*) cgi_method_not_allowed;;
esac
