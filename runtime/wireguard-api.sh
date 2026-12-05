#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/network.sh"
. "$QM_ROOT/dns-native.sh"
. "$QM_ROOT/wireguard-native.sh"
cgi_headers;cgi_handle_options
reject(){ cgi_error wireguard "$1";exit 0; }
case "${REQUEST_METHOD:-}" in
GET) wg_status;;
POST)
 cgi_read_post
 native_identity_guard && wg_capable || reject 'This router does not meet the verified WireGuard requirements.'
 action=$(printf '%s' "$POST_DATA"|jq -er '.action|select(.=="install" or .=="import" or .=="new_server" or .=="save" or .=="remove" or .=="start" or .=="stop" or .=="peer_add" or .=="peer_edit" or .=="peer_remove" or .=="export" or .=="peer_export" or .=="register_warp" or .=="license_warp" or .=="trace" or .=="forget_warp")') || reject 'Choose a WireGuard action.'
 printf '%s' "$POST_DATA"|jq -e '.confirmed==true' >/dev/null || reject 'Confirm this action.'
 if [ "$action" != install ];then wg_installed || reject 'Install the optional WireGuard and WARP tools first.';fi
 if [ "$action" = register_warp ];then printf '%s' "$POST_DATA"|jq -e '.tos_accepted==true' >/dev/null || reject 'Read and accept the Cloudflare consumer terms before registering.';fi
 case "$action" in install|import|new_server|register_warp|license_warp|forget_warp) ;;*) slot=$(printf '%s' "$POST_DATA"|jq -er '.slot|select(type=="number")|tostring');wg_slot "$slot" && wg_read "$slot" >/dev/null || reject 'Select a saved profile.';;esac
 exec 9>"$QM_RUN/wireguard-start.lock";flock -n 9 || reject 'Another VPN request is starting.'
 ubus call service list '{"name":"qmi-wireguard-job"}' | jq -e '.["qmi-wireguard-job"].instances.worker.running==true' >/dev/null && reject 'A VPN operation is still running.'
 case "$action" in stop|remove) printf '1\n' > "$QM_RUN/wireguard-cancel-resume-$slot";;esac
 case "$action" in
 export|peer_export)
  if [ "$action" = export ];then value=$(wg_read "$slot"|"$wg_helper" profile-export) || reject 'Profile export failed.'
  else value=$({ wg_read "$slot";printf '%s' "$POST_DATA"; }|jq -sc '{profile:.[0],public_key:.[1].public_key}'|"$wg_helper" profile-export-peer) || reject 'Set a public endpoint and choose a generated client peer.';fi
  printf '%s' "$value"|jq '.+{success:true}';exit 0;;
 esac
 printf '%s' "$POST_DATA" > "$QM_RUN/wireguard-pending.json" && chmod 600 "$QM_RUN/wireguard-pending.json" || reject 'Could not stage this request.'
 wg_write starting 'Starting VPN operation.';command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/wireguard-worker.sh"]')
 net_spawn qmi-wireguard-job "$command" || { rm -f "$QM_RUN/wireguard-pending.json";reject 'Could not start the VPN operation.'; }
 wg_status;;
*) cgi_method_not_allowed;;
esac
