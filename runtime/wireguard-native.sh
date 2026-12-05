#!/bin/sh
export QM_ROOT QM_RUN
wg_helper=$QM_ROOT/bin/net-control
wg_home=$QM_ROOT/state/wireguard
wg_tools=$QM_ROOT/state/wireguard-tools
wg_meta=$QM_ROOT/wireguard.json
wg_mark=QMI-WIREGUARD-1
wg_slot(){ case "$1" in [1-8]) return 0;;*) return 1;;esac; }
wg_private(){
 local dir=$1
 [ ! -L "$dir" ] || return 1
 if [ ! -e "$dir" ];then mkdir -m 700 "$dir" && printf '%s\n' "$wg_mark" > "$dir/owner" || return 1;fi
 [ -d "$dir" ] && [ "$(stat -c %u "$dir")" = 0 ] && [ ! -L "$dir/owner" ] && [ "$(cat "$dir/owner")" = "$wg_mark" ]
}
wg_capable(){ nd_capable && [ -c /dev/net/tun ] && command -v wg >/dev/null; }
wg_installed(){
 local bin
 [ ! -L "$wg_tools" ] && [ "$(cat "$wg_tools/owner" 2>/dev/null)" = "$wg_mark" ] || return 1
 for bin in wireguard-go wgcf;do [ -x "$wg_tools/bin/$bin" ] && [ ! -L "$wg_tools/bin/$bin" ] && [ "$(sha256sum "$wg_tools/bin/$bin"|cut -d' ' -f1)" = "$(jq -r --arg bin "$bin" '.binaries[$bin]' "$wg_meta")" ] || return 1;done
}
wg_install(){
 local tmp url expected entries
 wg_installed && return 0
 [ ! -e "$wg_tools" ] && [ ! -L "$wg_tools" ] || return 1
 tmp=$(mktemp -d "$QM_RUN/wg-install.XXXXXXXX") || return 1
 url=$(jq -er .url "$wg_meta");expected=$(jq -er .sha256 "$wg_meta")
 case "$url" in https://raw.githubusercontent.com/ElReyDeHotspot/Fx4K-Updates/*) ;;*) rm -rf "$tmp";return 1;;esac
 if ! curl -q --noproxy '*' -fLsS --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize 16000000 -o "$tmp/tools.tar.gz" "$url" 2>/dev/null || [ "$(sha256sum "$tmp/tools.tar.gz"|cut -d' ' -f1)" != "$expected" ];then rm -rf "$tmp";return 1;fi
 entries=$(tar -tzf "$tmp/tools.tar.gz") || { rm -rf "$tmp";return 1; }
 # Archive bytes are pinned by the signed QManager runtime. Extract only named files.
 mkdir -m 700 "$tmp/tools" && tar -xzf "$tmp/tools.tar.gz" -C "$tmp/tools" bin/wireguard-go bin/wgcf licenses/WireGuard-go.txt licenses/wgcf.txt || { rm -rf "$tmp";return 1; }
 printf '%s\n' "$wg_mark" > "$tmp/tools/owner";chmod 700 "$tmp/tools/bin/"*
 mv "$tmp/tools" "$wg_tools";rm -rf "$tmp";wg_installed
}
wg_read(){ [ ! -L "$wg_home" ] && [ "$(cat "$wg_home/owner" 2>/dev/null)" = "$wg_mark" ] && wg_slot "$1" && [ ! -L "$wg_home/$1.json" ] && [ -f "$wg_home/$1.json" ] && cat "$wg_home/$1.json"; }
wg_save(){ local slot=$1 temp;wg_slot "$slot" && wg_private "$wg_home" && [ ! -L "$wg_home/$slot.json" ] || return 1;temp=$(mktemp "$wg_home/.profile.XXXXXXXX") || return 1
 "$wg_helper" profile-validate > "$temp" && chmod 600 "$temp" && sync && mv "$temp" "$wg_home/$slot.json" && sync || { rm -f "$temp";return 1; }
}
wg_free(){ local n;for n in 1 2 3 4 5 6 7 8;do [ -e "$wg_home/$n.json" ] || { echo "$n";return 0; };done;return 1; }
wg_running(){ ubus call service list "{\"name\":\"qmi-wireguard-$1\"}" | jq -e --arg name "qmi-wireguard-$1" --arg bin "$wg_tools/bin/wireguard-go" --arg iface "qmiwg$1" '.[$name].instances.worker|.running==true and .command==[$bin,"-f",$iface]' >/dev/null; }
wg_owned_link(){ ip -j link show dev "qmiwg$1" 2>/dev/null | jq -e --arg owner "$wg_mark" 'length==1 and .[0].ifalias==$owner' >/dev/null; }
wg_dns(){
 local n profile dns='[]' interfaces='[]' bindings='{}'
 for n in 1 2 3 4 5 6 7 8;do
  [ -s "$QM_RUN/wireguard-active-$n.json" ] && wg_running "$n" || continue
  profile=$(wg_read "$n") || continue
  if printf '%s' "$profile" | jq -e '.role=="client" and .use_dns==true and (.dns|length)>0' >/dev/null;then dns=$(printf '%s' "$profile"|jq -c .dns);bindings=$(printf '%s' "$profile"|jq '{ipv4:([.addresses[]|select(contains(":")|not)|split("/")[0]][0]),ipv6:([.addresses[]|select(contains(":"))|split("/")[0]][0])}');fi
  if printf '%s' "$profile" | jq -e '.role=="server" and .allow_management==true and (.dns|length)>0' >/dev/null;then interfaces=$(printf '%s' "$interfaces"|jq --arg iface "qmiwg$n" '.+[$iface]');fi
 done
 if [ "$dns" != '[]' ];then printf '%s' "$dns" | jq '{schema:1,mode:"manual",ipv4:[.[]|select(contains(":")|not)],ipv6:[.[]|select(contains(":"))],redirect:true}' > "$QM_RUN/wireguard-dns.json";else rm -f "$QM_RUN/wireguard-dns.json";fi
 printf '%s' "$interfaces" > "$QM_RUN/wireguard-dns-interfaces.json"
 printf '%s' "$bindings" > "$QM_RUN/wireguard-dns-bindings.json"
 nd_apply "$(nd_saved)" && nd_monitor
}
wg_start(){
 local slot=$1 profile role n iface spec command
 wg_slot "$slot" && wg_installed && profile=$(wg_read "$slot"|"$wg_helper" profile-validate) || return 1
 role=$(printf '%s' "$profile"|jq -r .role);iface=qmiwg$slot
 if [ "$role" = client ];then
  # A single managed client avoids competing default routes and DNS ownership.
  for n in 1 2 3 4 5 6 7 8;do [ "$n" = "$slot" ] && continue;if [ -s "$QM_RUN/wireguard-active-$n.json" ] && wg_read "$n" | jq -e '.role=="client"' >/dev/null;then return 1;fi;done
  if jq -e '.connect_requested==true' "$QM_ROOT/config/speedify.json" >/dev/null 2>&1 || ip link show dev connectify0 >/dev/null 2>&1;then return 1;fi
 fi
 if wg_running "$slot";then wg_owned_link "$slot" || return 1
 else
  # Never adopt or delete somebody else's interface.
  ip link show dev "$iface" >/dev/null 2>&1 && return 1
  spec=$(jq -cn --arg name "qmi-wireguard-$slot" --arg bin "$wg_tools/bin/wireguard-go" --arg iface "$iface" '{name:$name,instances:{worker:{command:[$bin,"-f",$iface],env:{GOMEMLIMIT:"48MiB",GOMAXPROCS:"2"},stdout:false,stderr:false}}}')
  ubus call service set "$spec" >/dev/null || return 1
  n=0;until ip link show dev "$iface" >/dev/null 2>&1;do n=$((n+1));[ "$n" -lt 50 ] || return 1;sleep 0.1;done
  ip link set dev "$iface" alias "$wg_mark" || return 1
 fi
 printf '%s' "$profile" | jq --argjson slot "$slot" '{slot:$slot,profile:.}' | "$wg_helper" network-up >/dev/null || { wg_stop "$slot";return 1; }
 wg_dns || { wg_stop "$slot";return 1; }
 printf '1\n' > "$QM_RUN/wireguard-wanted-$slot"
 if ! ubus call service list '{"name":"qmi-wireguard-monitor"}' | jq -e '.["qmi-wireguard-monitor"].instances.worker.running==true' >/dev/null;then command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/wireguard-monitor.sh"]');net_spawn qmi-wireguard-monitor "$command";fi
}
wg_stop(){
 local slot=$1 daemon n=0 service
 wg_slot "$slot" || return 1
 rm -f "$QM_RUN/wireguard-wanted-$slot"
 # Preserve foreign interfaces, rules and processes even if they use our name.
 if ip link show dev "qmiwg$slot" >/dev/null 2>&1;then wg_owned_link "$slot" || return 1;fi
 service=$(ubus call service list "{\"name\":\"qmi-wireguard-$slot\"}") || return 1
 printf '%s' "$service" | jq -e --arg name "qmi-wireguard-$slot" --arg bin "$wg_tools/bin/wireguard-go" --arg iface "qmiwg$slot" '(.[$name].instances.worker//null) as $worker|$worker==null or $worker.command==[$bin,"-f",$iface]' >/dev/null || return 1
 daemon=$(printf '%s' "$service" | jq -r --arg name "qmi-wireguard-$slot" '.[$name].instances.worker.pid//empty')
 printf '{"slot":%s}' "$slot" | "$wg_helper" network-down >/dev/null || return 1
 ubus call service delete "{\"name\":\"qmi-wireguard-$slot\"}" >/dev/null 2>&1 || true
 case "$daemon" in ''|*[!0-9]*) ;;*) while kill -0 "$daemon" 2>/dev/null;do n=$((n+1));[ "$n" -lt 100 ] || return 1;sleep 0.1;done;;esac
 if wg_owned_link "$slot";then ip link del dev "qmiwg$slot" 2>/dev/null || { ! ip link show dev "qmiwg$slot" >/dev/null 2>&1 || return 1; };fi
 rm -f "$QM_RUN/wireguard-trace-$slot.json"
 wg_dns
}
wg_write(){ jq -n --arg phase "$1" --arg message "$2" --argjson at "$(date +%s)" '{phase:$phase,message:$message,updated_at:$at}' > "$QM_RUN/wireguard-job.new" && mv "$QM_RUN/wireguard-job.new" "$QM_RUN/wireguard-job.json"; }
wg_status(){
 local installed=false profiles='[]' n profile counters handshakes running=false active=false trace job
 wg_installed && installed=true
 for n in 1 2 3 4 5 6 7 8;do
  profile=$(wg_read "$n"|"$wg_helper" profile-public 2>/dev/null) || continue
  running=false;active=false;counters='[]';handshakes='[]';wg_running "$n" && running=true
  if [ "$running" = true ] && wg_owned_link "$n" && [ -s "$QM_RUN/wireguard-active-$n.json" ];then
   active=true
   counters=$(wg show "qmiwg$n" transfer 2>/dev/null | jq -Rsc 'split("\n")|map(select(length>0)|split("\t")|{public_key:.[0],rx_bytes:(.[1]|tonumber),tx_bytes:(.[2]|tonumber)})') || counters='[]'
   handshakes=$(wg show "qmiwg$n" latest-handshakes 2>/dev/null | jq -Rsc 'split("\n")|map(select(length>0)|split("\t")|{public_key:.[0],at:(.[1]|tonumber)})') || handshakes='[]'
  fi
  trace=$(nd_json "$QM_RUN/wireguard-trace-$n.json")
  profiles=$(printf '%s' "$profiles" | jq --argjson profile "$profile" --argjson slot "$n" --argjson running "$running" --argjson active "$active" --argjson transfer "$counters" --argjson handshakes "$handshakes" --argjson trace "$trace" '.+[$profile+{slot:$slot,running:$running,active:$active,transfer:$transfer,handshakes:$handshakes,trace:$trace}]')
 done
 job=$(nd_json "$QM_RUN/wireguard-job.json")
 jq -n --argjson installed "$installed" --argjson profiles "$profiles" --argjson job "$job" --argjson account "$([ -s "$wg_home/account.toml" ] && echo true || echo false)" '{success:true,installed:$installed,profiles:$profiles,job:$job,warp_account:$account,implementation:"Userspace WireGuard; WARP uses the community wgcf integration."}'
}
wg_trace(){
 local slot=$1 address result tier=unverified
 wg_slot "$slot" && wg_owned_link "$slot" || return 1
 address=$(wg_read "$slot"|jq -r '.addresses[]|select(contains(":")|not)'|head -1|cut -d/ -f1);[ -n "$address" ] || return 1
 result=$(curl -q --noproxy '*' --interface "$address" -4 -fsS --proto '=https' --connect-timeout 5 --max-time 15 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null) || return 1
 case "$(printf '%s\n' "$result"|sed -n 's/^warp=//p')" in plus) tier=plus;;on) tier=on;;off) tier=off;;esac
 jq -n --arg tier "$tier" --argjson at "$(date +%s)" '{warp:$tier,checked_at:$at}' > "$QM_RUN/wireguard-trace-$slot.json"
 [ "$tier" = plus ] || [ "$tier" = on ]
}
