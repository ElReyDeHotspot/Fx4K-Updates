#!/bin/sh
nd_helper=$QM_ROOT/bin/net-control
nd_config=$QM_ROOT/config/manual-dns.json
nd_backup=$QM_ROOT/state/manual-dns-backup.json
nd_conf=/tmp/dnsmasq.d/qmanager-manual-dns.conf
nd_stub=/tmp/qmanager-manual-dns-resolv.conf
nd_mark=QMI-MANUAL-DNS-1
nd_json(){ local v;if v=$(jq -cs 'if length==1 and (.[0]|type)=="object" then .[0] else {} end' "$1" 2>/dev/null) && [ -n "$v" ];then printf '%s\n' "$v";else echo '{}';fi; }
nd_capable(){ [ -x "$nd_helper" ] && [ "$(sha256sum "$nd_helper"|cut -d' ' -f1)" = "$(jq -r .sha256 "$QM_ROOT/net-control.json")" ] && [ -d /tmp/dnsmasq.d ] && [ ! -L /tmp/dnsmasq.d ] && [ -f /var/etc/dnsmasq.conf.lan_dns ]; }
nd_validate(){ "$nd_helper" dns-validate; }
nd_saved(){ if [ -s "$nd_config" ];then nd_json "$nd_config" | nd_validate;else echo '{"schema":1,"mode":"carrier","ipv4":[],"ipv6":[],"redirect":false}';fi; }
nd_auto(){ awk '$1=="nameserver" {print $2}' /tmp/resolv.conf.d/resolv.conf.auto 2>/dev/null | jq -Rsc 'split("\n")|map(select(length>0))|unique'; }
nd_lan(){ ip -j -4 addr show br-lan | jq -er '.[0].addr_info[]|select(.scope=="global")|.local' | head -1; }
nd_snapshot(){
 local target
 [ ! -L /etc/resolv.conf ] || target=$(readlink /etc/resolv.conf)
 if [ "${target:-}" = "$nd_stub" ];then [ ! -L "$nd_backup" ] && jq -e '.schema==1 and (.target=="/tmp/resolv.conf.d/resolv.conf.auto" or .target=="/tmp/resolv.conf")' "$nd_backup" >/dev/null;return;fi
 case "${target:-}" in /tmp/resolv.conf.d/resolv.conf.auto|/tmp/resolv.conf) ;; *) return 1;;esac
 [ ! -L "$nd_backup" ] || return 1
 jq -n --arg target "$target" '{schema:1,target:$target}' > "$nd_backup.new" && chmod 600 "$nd_backup.new" && mv "$nd_backup.new" "$nd_backup"
}
nd_symlink(){ local dir;dir=$(mktemp -d /etc/.qmi-dns-link.XXXXXXXX) || return 1;ln -s "$1" "$dir/resolv.conf" && mv -f "$dir/resolv.conf" /etc/resolv.conf || { rmdir "$dir" 2>/dev/null;return 1; };rmdir "$dir"; }
nd_system(){
 local mode=$1 address target temp
 if [ "$mode" = carrier ];then
  if [ -L /etc/resolv.conf ] && [ "$(readlink /etc/resolv.conf)" = "$nd_stub" ];then target=$(jq -er 'select(.schema==1)|.target' "$nd_backup") || return 1;case "$target" in /tmp/resolv.conf.d/resolv.conf.auto|/tmp/resolv.conf) nd_symlink "$target";;*) return 1;;esac;fi
  return 0
 fi
 nd_snapshot || return 1
 address=$(nd_lan) || return 1;case "$address" in ''|*[!0-9.]*) return 1;;esac
 if [ -e "$nd_stub" ] || [ -L "$nd_stub" ];then [ ! -L "$nd_stub" ] && [ "$(stat -c %u "$nd_stub")" = 0 ] && grep -qx "# $nd_mark" "$nd_stub" || return 1;fi
 temp=$(mktemp /tmp/.qmi-dns-resolv.XXXXXXXX) || return 1
 printf '# %s\nnameserver %s\noptions timeout:2 attempts:2\n' "$nd_mark" "$address" > "$temp"
 chmod 644 "$temp" && chcon --reference=/tmp/resolv.conf.d/resolv.conf.auto "$temp" && mv "$temp" "$nd_stub" || { rm -f "$temp";return 1; }
 [ "$(readlink /etc/resolv.conf 2>/dev/null)" = "$nd_stub" ] || nd_symlink "$nd_stub"
}
nd_chain(){
 local tool=$1 chain=$2 enabled=$3 count
 if "$tool" -t nat -S "$chain" >/dev/null 2>&1;then "$tool" -t nat -C "$chain" -m comment --comment "$nd_mark" -j RETURN 2>/dev/null || return 1
 else "$tool" -t nat -N "$chain" && "$tool" -t nat -A "$chain" -m comment --comment "$nd_mark" -j RETURN || return 1;fi
 count=$("$tool" -t nat -S "$chain" | grep -c '^-A ')
 while [ "$count" -gt 1 ];do "$tool" -t nat -D "$chain" 1 || return 1;count=$((count-1));done
 if [ "$enabled" = true ];then
  "$tool" -t nat -I "$chain" 1 -i br-lan -p udp --dport 53 -j REDIRECT --to-ports 53 && "$tool" -t nat -I "$chain" 1 -i br-lan -p tcp --dport 53 -j REDIRECT --to-ports 53 || return 1
  "$tool" -t nat -C PREROUTING -m comment --comment "$nd_mark" -j "$chain" 2>/dev/null || "$tool" -t nat -I PREROUTING 1 -m comment --comment "$nd_mark" -j "$chain" || return 1
 else while "$tool" -t nat -C PREROUTING -m comment --comment "$nd_mark" -j "$chain" 2>/dev/null;do "$tool" -t nat -D PREROUTING -m comment --comment "$nd_mark" -j "$chain" || return 1;done;fi
}
nd_effective(){ local value=$1 override;if [ -s "$QM_RUN/wireguard-dns.json" ];then override=$(nd_json "$QM_RUN/wireguard-dns.json" | nd_validate) || return 1;printf '%s' "$override" | jq -e '.mode=="manual"' >/dev/null || return 1;value=$override;fi;printf '%s\n' "$value"; }
nd_apply(){
 local config mode temp redirect=false changed=false server iface cache ready=true tool chain binding family
 config=$(nd_effective "$1") || return 1;mode=$(printf '%s' "$config" | jq -r .mode)
 printf '%s' "$config" | jq -e '.mode!="carrier" and .redirect==true' >/dev/null && redirect=true
 cache="$(printf '%s' "$config" | sha256sum|cut -d' ' -f1) $(sha256sum "$QM_RUN/wireguard-dns-interfaces.json" 2>/dev/null|cut -d' ' -f1) $(sha256sum "$QM_RUN/wireguard-dns-bindings.json" 2>/dev/null|cut -d' ' -f1) $(nd_lan)"
 if [ -e "$nd_conf" ] || [ -L "$nd_conf" ];then [ ! -L "$nd_conf" ] && grep -qx "# $nd_mark" "$nd_conf" || return 1;fi
 if [ "$(cat "$QM_RUN/manual-dns-applied" 2>/dev/null)" = "$cache $(sha256sum "$nd_conf" 2>/dev/null|cut -d' ' -f1)" ];then
  for tool in iptables ip6tables;do chain=QMI_DNS4;[ "$tool" != ip6tables ] || chain=QMI_DNS6;if "$tool" -t nat -C PREROUTING -m comment --comment "$nd_mark" -j "$chain" 2>/dev/null;then [ "$redirect" = true ] || ready=false;else [ "$redirect" = false ] || ready=false;fi;done
  [ "$mode" = carrier ] || [ "$(readlink /etc/resolv.conf 2>/dev/null)" = "$nd_stub" ] || ready=false
  [ "$ready" != true ] || return 0
 fi
 rm -f "$QM_RUN/manual-dns-applied"
 temp=$(mktemp "$QM_RUN/manual-dns.XXXXXXXX") || return 1;printf '# %s\n' "$nd_mark" > "$temp"
 if [ "$mode" != carrier ];then
  printf 'no-resolv\n' >> "$temp"
  for server in $(printf '%s' "$config" | jq -r '.ipv4[],.ipv6[]');do
   binding=''
   if [ -s "$QM_RUN/wireguard-dns.json" ];then
    family=ipv4;case "$server" in *:*) family=ipv6;;esac
    binding=$(nd_json "$QM_RUN/wireguard-dns-bindings.json" | jq -er --arg family "$family" '.[$family]|select(type=="string" and length>0)') || { rm -f "$temp";return 1; }
    case "$binding" in *[!0-9a-fA-F:.]*|'') rm -f "$temp";return 1;;esac
   fi
   if [ -n "$binding" ];then printf 'server=%s@%s\n' "$server" "$binding" >> "$temp";else printf 'server=%s\n' "$server" >> "$temp";fi
  done
 fi
 if [ -s "$QM_RUN/wireguard-dns-interfaces.json" ];then for iface in $(jq -r '.[]' "$QM_RUN/wireguard-dns-interfaces.json");do case "$iface" in qmiwg[1-8]) printf 'interface=%s\n' "$iface" >> "$temp";;*) rm -f "$temp";return 1;;esac;done;fi
 if ! cmp -s "$temp" "$nd_conf";then cp "$temp" "$nd_conf.new" && chmod 644 "$nd_conf.new" && chcon --reference=/var/etc/dnsmasq.conf.lan_dns "$nd_conf.new" && mv "$nd_conf.new" "$nd_conf" || { rm -f "$temp";return 1; };changed=true;fi
 rm -f "$temp"
 dnsmasq --test -C /var/etc/dnsmasq.conf.lan_dns >/dev/null 2>&1 || return 1
 [ "$changed" != true ] || /etc/init.d/dnsmasq restart >/dev/null 2>&1 || return 1
 nd_system "$mode" && nd_chain iptables QMI_DNS4 "$redirect" && nd_chain ip6tables QMI_DNS6 "$redirect" || return 1
 printf '%s\n' "$config" > "$QM_RUN/manual-dns-effective.json"
 printf '%s %s\n' "$cache" "$(sha256sum "$nd_conf"|cut -d' ' -f1)" > "$QM_RUN/manual-dns-applied"
}
nd_status(){
 local saved effective capable=false override=false auto job
 saved=$(nd_saved) || saved='{"schema":1,"mode":"carrier","ipv4":[],"ipv6":[],"redirect":false}';effective=$(nd_effective "$saved") || effective=$saved
 [ ! -s "$QM_RUN/wireguard-dns.json" ] || override=true
 nd_capable && capable=true;auto=$(nd_auto);job=$(nd_json "$QM_RUN/manual-dns-job.json")
 jq -n --argjson capable "$capable" --argjson config "$saved" --argjson effective "$effective" --argjson auto "$auto" --argjson override "$override" --argjson job "$job" --argjson presets "$("$nd_helper" dns-presets 2>/dev/null || echo '[]')" '{success:true,capable:$capable,config:$config,effective:$effective,carrier_servers:$auto,vpn_dns_active:$override,presets:$presets,job:$job,note:"Plain DNS uses UDP/TCP 53. Optional LAN redirection also covers IPv6 clients using carrier-advertised DNS; encrypted DNS is not intercepted."}'
}
nd_write(){ jq -n --arg phase "$1" --arg message "$2" --argjson at "$(date +%s)" '{phase:$phase,message:$message,updated_at:$at}' > "$QM_RUN/manual-dns-job.new" && mv "$QM_RUN/manual-dns-job.new" "$QM_RUN/manual-dns-job.json"; }
nd_monitor(){
 local spec
 if [ "$(nd_saved|jq -r .mode)" = carrier ] && [ ! -s "$QM_RUN/wireguard-dns.json" ];then ubus call service delete '{"name":"qmi-manual-dns-monitor"}' >/dev/null 2>&1 || true;return 0;fi
 ubus call service list '{"name":"qmi-manual-dns-monitor"}' | jq -e '.["qmi-manual-dns-monitor"].instances.worker.running==true' >/dev/null && return 0
 spec=$(jq -cn --arg root "$QM_ROOT" '{name:"qmi-manual-dns-monitor",instances:{worker:{command:["/bin/sh",$root+"/dns-monitor.sh"],respawn:[3600,5,3],stdout:false,stderr:false}}}')
 ubus call service set "$spec" >/dev/null
}
