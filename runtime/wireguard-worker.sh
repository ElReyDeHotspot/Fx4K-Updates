#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/network.sh"
. "$QM_ROOT/dns-native.sh"
. "$QM_ROOT/wireguard-native.sh"
umask 077
exec 9>"$QM_RUN/wireguard-job.lock";flock -n 9 || exit 0
cleanup(){ rm -f "$QM_RUN/wireguard-pending.json" "$QM_RUN/wgcf-generated.conf" "$QM_RUN/wgcf-command.log";unset WGCF_LICENSE_KEY; }
trap cleanup EXIT
fail(){ wg_write failed "$1";exit 1; }
exec 8>"$QM_RUN/deploy.lock";n=0;until flock -n 8;do n=$((n+1));[ "$n" -lt 100 ] || fail 'A QManager update is running. Retry shortly.';sleep 0.1;done
exec 7>"$QM_RUN/network-write.lock";n=0;until flock -n 7;do n=$((n+1));[ "$n" -lt 100 ] || fail 'A network operation is running. Retry shortly.';sleep 0.1;done
native_identity_guard && wg_capable && wg_private "$wg_home" || fail 'The verified VPN environment is unavailable.'
request=$(nd_json "$QM_RUN/wireguard-pending.json");action=$(printf '%s' "$request"|jq -r .action);slot=$(printf '%s' "$request"|jq -r '.slot//0')
wg_write working 'Applying VPN operation. Router management remains on the LAN.'
case "$action" in
install) wg_install || fail 'Tool download or checksum verification failed. No VPN was started.';;
import|new_server)
 slot=$(wg_free) || fail 'Eight profiles are already saved. Remove one first.'
 if [ "$action" = import ];then profile=$(printf '%s' "$request"|jq '{name,role,config,routing,use_dns,boot,kill_switch}'|"$wg_helper" profile-import 2>/dev/null) || fail 'Invalid WireGuard configuration. Import supports addresses, keys, peers, DNS and MTU; executable hooks and custom tables are rejected.'
 else profile=$(printf '%s' "$request"|jq '.profile'|"$wg_helper" profile-new-server 2>/dev/null) || fail 'Invalid server addresses, endpoint, port or settings.';fi
 if [ "$action" = import ] && printf '%s' "$request"|jq -e '.is_warp==true' >/dev/null;then profile=$(printf '%s' "$profile"|jq '.kind="warp"');fi
 printf '%s' "$profile"|wg_save "$slot" || fail 'Could not save the private profile.' ;;
save|peer_add|peer_edit|peer_remove)
 wg_slot "$slot" && profile=$(wg_read "$slot") || fail 'Profile not found.'
 [ ! -s "$QM_RUN/wireguard-wanted-$slot" ] || fail 'Stop this profile before editing it.'
 case "$action" in
 save) profile=$( { printf '%s\n' "$profile";printf '%s' "$request"|jq .changes; }|jq -sc '{profile:.[0],changes:.[1]}'|"$wg_helper" profile-merge 2>/dev/null) || fail 'Invalid profile settings.';;
 peer_add) profile=$( { wg_read "$slot";printf '%s' "$request"; }|jq -sc '{profile:.[0],name:.[1].name,public_key:(.[1].public_key//""),allowed_ips:(.[1].allowed_ips//[]),preshared_key:(.[1].preshared_key//"")}'|"$wg_helper" profile-add-peer 2>/dev/null) || fail 'Invalid peer keys or networks, or the client address pool is exhausted.';;
 peer_edit) profile=$( { wg_read "$slot";printf '%s' "$request"; }|jq -sc '{profile:.[0],peer:.[1].peer,clear_psk:(.[1].clear_psk//false)}'|"$wg_helper" profile-edit-peer 2>/dev/null) || fail 'Invalid peer settings.';;
 peer_remove) profile=$( { printf '%s\n' "$profile";printf '%s' "$request"; }|jq -sc '{profile:.[0],public_key:.[1].public_key}'|"$wg_helper" profile-remove-peer 2>/dev/null) || fail 'Could not remove this peer.';;
 esac
 printf '%s' "$profile"|wg_save "$slot" || fail 'Could not save profile changes.';;
remove) wg_slot "$slot" && wg_stop "$slot" && rm -f "$wg_home/$slot.json" || fail 'Profile removal did not complete.';if [ "$(jq -r '.slot//0' "$wg_home/account-profile.json" 2>/dev/null)" = "$slot" ];then rm -f "$wg_home/account-profile.json";fi;sync;;
start) wg_slot "$slot" || fail 'Select a saved profile.';rm -f "$QM_RUN/wireguard-cancel-resume-$slot";wg_start "$slot" || fail 'Tunnel start failed. Check installation, addresses, peer endpoint and conflicting VPNs. A second VPN client or active Speedify connection must be stopped first.'
 profile=$(wg_read "$slot");address=$(printf '%s' "$profile"|jq -r '.addresses[0]'|cut -d/ -f1)
 # Send a bounded probe to initiate the handshake. A server can wait for peers.
 if [ "$(printf '%s' "$profile"|jq -r .role)" = client ];then
  case "$address" in *:*) ping6 -I "$address" -c 1 -W 2 2606:4700:4700::1111 >/dev/null 2>&1 || true;;*) ping -I "$address" -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 || true;;esac
  n=0;until wg show "qmiwg$slot" latest-handshakes | awk '$2>0{ok=1} END{exit !ok}';do n=$((n+1));[ "$n" -lt 12 ] || { wg_write complete 'Tunnel configured; no peer handshake yet. Check the endpoint and provider credentials.';exit 0; };sleep 1;done
 fi;;
stop) wg_slot "$slot" && wg_stop "$slot" || fail 'Stopping this tunnel or restoring DNS was not verified.';;
trace) wg_slot "$slot" && wg_trace "$slot" || fail 'WARP verification failed. The tunnel must be running and carrying HTTPS traffic. A stored license alone does not verify WARP+.';;
register_warp|license_warp)
 wg_installed || fail 'Install the optional tools first.'
 slot=$(jq -r '.slot//0' "$wg_home/account-profile.json" 2>/dev/null)
 if wg_slot "$slot";then [ ! -s "$QM_RUN/wireguard-wanted-$slot" ] || fail 'Stop the WARP profile before changing its account or license.';fi
 if [ "$action" = register_warp ];then
  printf '%s' "$request"|jq -e '.tos_accepted==true' >/dev/null || fail 'Accept Cloudflare consumer terms to register.'
  [ ! -e "$wg_home/account.toml" ] || fail 'An account is already stored. Use its license control or import an existing profile.'
  printf '%s' '{"action":"register","tos_accepted":true}' | "$wg_helper" warp-run >/dev/null 2>&1 || fail 'Cloudflare registration did not complete. No connection was started.'
 else
  [ -s "$wg_home/account.toml" ] && [ ! -L "$wg_home/account.toml" ] || fail 'Register a WARP account first, or import an existing WARP+ profile.'
  WGCF_LICENSE_KEY=$(printf '%s' "$request"|jq -er '.license|select(type=="string" and length>0 and length<=128)') || fail 'Enter an existing WARP+ license key.'
  case "$WGCF_LICENSE_KEY" in *[!A-Za-z0-9-]*) fail 'Invalid WARP+ license format.';;esac;export WGCF_LICENSE_KEY
  printf '%s' '{"action":"update"}' | "$wg_helper" warp-run >/dev/null 2>&1 || fail 'Cloudflare did not verify the license update. Check the subscription and device limit.'
  unset WGCF_LICENSE_KEY
 fi
 chmod 600 "$wg_home/account.toml"
 printf '%s' '{"action":"generate"}' | "$wg_helper" warp-run >/dev/null 2>&1 || fail 'Account saved, but profile generation failed. Retry or import a provider profile.'
 slot=$(jq -r '.slot//0' "$wg_home/account-profile.json" 2>/dev/null);wg_slot "$slot" || slot=$(wg_free) || fail 'No profile slot is available.'
 [ ! -s "$QM_RUN/wireguard-wanted-$slot" ] || fail 'Stop the WARP profile before updating its account.'
 profile=$(jq -Rsc '{name:"Cloudflare WARP",role:"client",config:.,routing:"lan",use_dns:true,boot:false,kill_switch:false}' "$QM_RUN/wgcf-generated.conf"|"$wg_helper" profile-import 2>/dev/null|jq '.kind="warp"') || fail 'Generated profile could not be validated.'
 printf '%s' "$profile"|wg_save "$slot" || fail 'Could not save the WARP profile.'
 printf '{"slot":%s}\n' "$slot" > "$wg_home/account-profile.json";sync;;
forget_warp)
 # Local account removal does not revoke a paid subscription or imported profile.
 rm -f "$wg_home/account.toml" "$wg_home/account-profile.json";sync;;
*) fail 'Unsupported VPN operation.';;
esac
wg_write complete 'VPN operation completed. Check peer handshakes and transferred bytes to verify connectivity.'
