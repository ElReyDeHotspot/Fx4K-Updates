#!/bin/sh
# Vendor networking stays in a private namespace. Host mangle/marks are untouched.
sp_base=/data/qmi-speedify
sp_ns=qmi-speedify
sp_ns_dir=/etc/netns/qmi-speedify
sp_config=$QM_ROOT/config/speedify.json
sp_meta=$QM_ROOT/speedify.json
sp_marker=QMI-SPEEDIFY-1
sp_owned(){ [ ! -L "$sp_base" ] && [ -d "$sp_base" ] && [ "$(stat -c %u "$sp_base")" = 0 ] && [ "$(cat "$sp_base/$sp_marker" 2>/dev/null)" = 1 ]; }
sp_installed(){
    local version p
    sp_owned || return 1
    version=$(jq -r .version "$sp_meta");p=$sp_base/$version/usr/share/speedify
    [ "$(cat "$sp_base/$version/package.sha256" 2>/dev/null)" = "$(jq -r .sha256 "$sp_meta")" ] && [ -x "$p/speedify" ] && [ -x "$p/speedify_cli" ]
}
sp_gui_installed(){
    local p
    sp_installed || return 1
    p=$sp_base/$(jq -r .version "$sp_meta")/usr/share/luci-app-speedify
    [ ! -L "$p" ] && [ -f "$p/docroot/index.html.gz" ] && [ "$(cat "$p/package.sha256" 2>/dev/null)" = "$(jq -r .gui_sha256 "$sp_meta")" ]
}
sp_running(){ ubus call service list '{"name":"qmi-speedify"}' 2>/dev/null | jq -e '.["qmi-speedify"].instances.worker.running==true' >/dev/null; }
sp_lock(){ local n=0;until flock -n "$1";do n=$((n+1));[ "$n" -lt 50 ] || return 1;sleep 0.1;done; }
sp_cli(){
    local file pid guard rc
    sp_owned || return 1
    file=$(mktemp "$QM_RUN/speedify-cli.XXXXXX") || return 1
    ip netns exec "$sp_ns" /bin/sh "$QM_ROOT/speedify-run.sh" cli "$@" > "$file" 2>/dev/null & pid=$!
    (sleep 6;kill -TERM "$pid" 2>/dev/null || true) </dev/null >/dev/null 2>&1 & guard=$!
    wait "$pid" 2>/dev/null;rc=$?;kill "$guard" 2>/dev/null || true;wait "$guard" 2>/dev/null || true
    if [ "$rc" = 0 ];then jq -ces 'last' "$file";rc=$?;fi
    rm -f "$file";return "$rc"
}
sp_save(){
    jq -n --argjson boot "$1" --argjson connect "$2" '{schema:1,installed:true,boot_enabled:$boot,connect_requested:$connect}' > "$sp_config.new" && chmod 600 "$sp_config.new" && mv "$sp_config.new" "$sp_config"
}
sp_namespace_owned(){ ip -j link show dev qmspl 2>/dev/null | jq -e '.[0].ifalias=="QMI-SPEEDIFY-1"' >/dev/null; }
sp_ns_dir_owned(){ [ ! -L "$sp_ns_dir" ] && [ -d "$sp_ns_dir" ] && [ "$(stat -c %u "$sp_ns_dir")" = 0 ] && [ ! -L "$sp_ns_dir/resolv.conf" ] && grep -qx "# $sp_marker" "$sp_ns_dir/resolv.conf" 2>/dev/null; }
sp_ns_setup(){
  (
    local host inside cidr base table pref
    if ip netns list | awk '{print $1}' | grep -qx "$sp_ns";then sp_namespace_owned && sp_ns_dir_owned || return 1;return 0;fi
    if [ -e "$sp_ns_dir" ] || [ -L "$sp_ns_dir" ];then sp_ns_dir_owned || return 1;fi
    for host in qmspc qmspw qmspl;do ip link show dev "$host" >/dev/null 2>&1 && return 1;done
    [ ! -L "${sp_ns_dir%/*}" ] || return 1
    [ -d "${sp_ns_dir%/*}" ] || mkdir -m 755 "${sp_ns_dir%/*}" || return 1
    for table in 51037 51038 51039;do [ -z "$(ip -4 route show table "$table" 2>/dev/null)" ] || return 1;done
    # These are dedicated transit ranges, not additional LANs. Refuse overlap
    # with an existing connected or VPN route before creating them.
    ip -j -4 route show table all | jq -e '
      def ipnum:split(".")|map(tonumber)|reduce .[] as $n(0;.*256+$n);
      all(.[]|select(.dst!=null and .dst!="default");(.dst|split("/")) as $d|($d[1]//"32"|tonumber) as $bits|
        if $bits==0 then true else ($d[0]|ipnum) as $start|pow(2;32-$bits) as $span|
          all(["10.253.237.0","10.253.238.0","10.253.239.0"][];ipnum as $n|($n+3<$start or $n>=$start+$span)) end)' >/dev/null || return 1
    ip -j rule show | jq -e 'all(.[];(.priority<879 or .priority>884) and .priority!=890)' >/dev/null || return 1
    ip netns add "$sp_ns" || return 1
    trap 'ip netns delete "$sp_ns" 2>/dev/null || true' EXIT
    if [ ! -d "$sp_ns_dir" ];then mkdir -m 700 "$sp_ns_dir" || return 1;fi
    [ ! -L "$sp_ns_dir/resolv.conf" ] || return 1
    printf '# QMI-SPEEDIFY-1\nnameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$sp_ns_dir/resolv.conf" || return 1
    ip netns exec "$sp_ns" ip link set lo up || return 1
    for base in 'qmspc cellular0 237' 'qmspw wifiwan0 238' 'qmspl lan0 239';do
        set -- $base;host=$1;inside=$2;cidr=$3
        ip link add "$host" type veth peer name "$inside" netns "$sp_ns" || return 1
        ip link set dev "$host" alias "$sp_marker"
        ip address add "10.253.$cidr.1/30" dev "$host" && ip link set "$host" up || return 1
        ip netns exec "$sp_ns" ip address add "10.253.$cidr.2/30" dev "$inside" && ip netns exec "$sp_ns" ip link set "$inside" up || return 1
    done
    ip netns exec "$sp_ns" sysctl -qw net.ipv4.ip_forward=1 || return 1
    # The vendor API binds 0.0.0.0:9330. Only namespace-local CLI can reach it.
    ip netns exec "$sp_ns" iptables -I INPUT 1 ! -i lo -p tcp --dport 9330 -j DROP || return 1
    ip netns exec "$sp_ns" ip6tables -I INPUT 1 ! -i lo -p tcp --dport 9330 -j DROP || return 1
    ip netns exec "$sp_ns" iptables -t nat -A POSTROUTING -o connectify0 -j MASQUERADE || return 1
    trap - EXIT
  )
}
sp_chain(){
    local table=$1 chain=$2
    if iptables -t "$table" -S "$chain" >/dev/null 2>&1;then
        iptables -t "$table" -C "$chain" -m comment --comment "$sp_marker" -j RETURN 2>/dev/null || return 1
    else
        iptables -t "$table" -N "$chain" && iptables -t "$table" -A "$chain" -m comment --comment "$sp_marker" -j RETURN || return 1
    fi
}
sp_route_owned(){
    # Refuse another application's occupied preferences or tables.
    local pref table src
    ip -j rule show | jq -e 'def dest: if .dstlen!=null then .dst+"/"+(.dstlen|tostring) else .dst end;all(.[];if .priority==882 then dest=="10.253.237.0/30" and .table=="main" elif .priority==883 then dest=="10.253.238.0/30" and .table=="main" elif .priority==884 then dest=="10.253.239.0/30" and .table=="main" else true end)' >/dev/null || return 1
    for pref in 880 881 890;do
        case "$pref" in 880) src=10.253.237.2;table=51037;;881) src=10.253.238.2;table=51038;;890) src='';table=51039;;esac
        ip -j rule show | jq -e --argjson p "$pref" --argjson t "$table" --arg src "$src" 'all(.[];if .priority==$p then (.table|tostring)==($t|tostring) and (if $src=="" then (.iif//.iifname)=="br-lan" else .src==$src or .src==($src+"/32") end) else true end)' >/dev/null || return 1
    done
}
sp_wan_route(){
    local inside=$1 host=$2 octet=$3 table=$4 pref=$5 dev=$6 gateway=$7
    if [ -z "$dev" ];then
        ip netns exec "$sp_ns" ip route del default dev "$inside" 2>/dev/null || true
        ip route flush table "$table" 2>/dev/null || true
        return 0
    fi
    case "$dev" in rmnet_data[0-9]|rmnet_data[0-9][0-9]|qmwan0) ;;*) return 1;;esac
    case "$gateway" in *[!0-9.]*) return 1;;esac
    if [ -n "$gateway" ];then ip route replace table "$table" default via "$gateway" dev "$dev" onlink || return 1
    else ip route replace table "$table" default dev "$dev" || return 1;fi
    ip -j rule show | jq -e --argjson p "$pref" 'any(.[];.priority==$p)' >/dev/null || ip rule add pref "$pref" from "10.253.$octet.2/32" lookup "$table" || return 1
    ip netns exec "$sp_ns" ip route replace default via "10.253.$octet.1" dev "$inside" metric "$pref" || return 1
}
sp_fw4(){
    local current=$1 chain jump old batch dev host address
    nft list chain inet fw4 forward >/dev/null 2>&1 || return 0
    chain=$(nft -j list chain inet fw4 qmi_speedify_fwd 2>/dev/null) || chain=null
    if [ "$chain" != null ];then
        printf '%s' "$chain" | jq -e 'any(.nftables[];.chain.comment=="QMI-SPEEDIFY-1")' >/dev/null || return 1
    fi
    jump=$(nft -j list chain inet fw4 forward | jq -r 'any(.nftables[];.rule.comment=="QMI-SPEEDIFY-1" and any(.rule.expr[]?;.jump.target=="qmi_speedify_fwd"))') || return 1
    old=$(cat "$QM_RUN/speedify-fw4.json" 2>/dev/null) || old=null
    [ "$chain" = null ] || [ "$jump" != true ] || [ "$old" != "$current" ] || return 0
    batch=$(mktemp "$QM_RUN/speedify-nft.XXXXXX") || return 1
    if [ "$chain" = null ];then printf '%s\n' 'add chain inet fw4 qmi_speedify_fwd { comment "QMI-SPEEDIFY-1"; }' > "$batch"
    else printf '%s\n' 'flush chain inet fw4 qmi_speedify_fwd' > "$batch";fi
    for dev in "$(printf '%s' "$current"|jq -r '.cell.dev//empty')" "$(printf '%s' "$current"|jq -r '.wifi.dev//empty')";do
        [ -n "$dev" ] || continue
        if [ "$dev" = qmwan0 ];then host=qmspw;address=10.253.238.2;else host=qmspc;address=10.253.237.2;fi
        case "$dev" in qmwan0|rmnet_data[0-9]|rmnet_data[0-9][0-9]) ;;*) rm -f "$batch";return 1;;esac
        printf 'add rule inet fw4 qmi_speedify_fwd iifname "%s" oifname "%s" ip saddr %s accept\n' "$host" "$dev" "$address" >> "$batch"
        printf 'add rule inet fw4 qmi_speedify_fwd iifname "%s" oifname "%s" ip daddr %s ct state established,related accept\n' "$dev" "$host" "$address" >> "$batch"
    done
    printf '%s\n' 'add rule inet fw4 qmi_speedify_fwd iifname "br-lan" oifname "qmspl" meta nfproto ipv4 accept' 'add rule inet fw4 qmi_speedify_fwd iifname "qmspl" oifname "br-lan" meta nfproto ipv4 ct state established,related accept' >> "$batch"
    [ "$jump" = true ] || printf '%s\n' 'insert rule inet fw4 forward jump qmi_speedify_fwd comment "QMI-SPEEDIFY-1"' >> "$batch"
    if nft -f "$batch";then rm -f "$batch";printf '%s\n' "$current" > "$QM_RUN/speedify-fw4.json"
    else rm -f "$batch";return 1;fi
}
sp_reconcile(){
    local routes links cell wifi dev gateway current old lan
    sp_namespace_owned && sp_route_owned || return 1
    ip netns exec "$sp_ns" iptables -C INPUT ! -i lo -p tcp --dport 9330 -j DROP 2>/dev/null || ip netns exec "$sp_ns" iptables -I INPUT 1 ! -i lo -p tcp --dport 9330 -j DROP || return 1
    routes=$(ip -j -4 route show table all) || return 1
    links=$(ip -j link show) || return 1
    cell=$(printf '%s' "$routes" | jq -c --argjson links "$links" '[.[]|select((.table|tostring)!="51037" and .dst=="default" and (.dev//""|startswith("rmnet_data")))|. as $r|select(any($links[];.ifname==$r.dev and (.flags|index("UP")!=null)))]|sort_by(.metric//0)|.[0]//null')
    wifi=$(printf '%s' "$routes" | jq -c --argjson links "$links" '[.[]|select((.table|tostring)!="51038" and .dst=="default" and .dev=="qmwan0")|. as $r|select(any($links[];.ifname==$r.dev and (.flags|index("UP")!=null)))]|sort_by(.metric//0)|.[0]//null')
    # Native mwan tables predate these links. Return traffic must use the main
    # table's connected namespace routes instead of a restored WAN mark.
    for dev in '882 237' '883 238' '884 239';do
        set -- $dev
        ip -j rule show | jq -e --argjson p "$1" 'any(.[];.priority==$p)' >/dev/null || ip rule add pref "$1" to "10.253.$2.0/30" lookup main || return 1
    done
    for dev in cell wifi;do
        if [ "$dev" = cell ];then current=$cell;else current=$wifi;fi
        gateway=$(printf '%s' "$current" | jq -r '.dev//empty')
        if [ -n "$gateway" ] && ! ip -j link show dev "$gateway" | jq -e '.[0].flags|index("UP")!=null' >/dev/null;then
            if [ "$dev" = cell ];then cell=null;else wifi=null;fi
        fi
    done
    current=$(jq -cn --argjson cell "$cell" --argjson wifi "$wifi" '{cell:$cell,wifi:$wifi}')
    sp_fw4 "$current" || return 1
    old=$(cat "$QM_RUN/speedify-uplinks.json" 2>/dev/null) || old=null
    if [ "$old" != "$current" ];then
        sp_wan_route cellular0 qmspc 237 51037 880 "$(printf '%s' "$cell"|jq -r '.dev//empty')" "$(printf '%s' "$cell"|jq -r '.gateway//empty')" || return 1
        sp_wan_route wifiwan0 qmspw 238 51038 881 "$(printf '%s' "$wifi"|jq -r '.dev//empty')" "$(printf '%s' "$wifi"|jq -r '.gateway//empty')" || return 1
        sp_chain nat QMI_SP_NAT && sp_chain filter QMI_SP_FWD || return 1
        iptables -t nat -F QMI_SP_NAT && iptables -F QMI_SP_FWD || return 1
        for dev in "$(printf '%s' "$cell"|jq -r '.dev//empty')" "$(printf '%s' "$wifi"|jq -r '.dev//empty')";do
            [ -n "$dev" ] || continue
            if [ "$dev" = qmwan0 ];then host=qmspw;gateway=10.253.238.2;else host=qmspc;gateway=10.253.237.2;fi
            iptables -t nat -A QMI_SP_NAT -s "$gateway/32" -o "$dev" -j MASQUERADE || return 1
            iptables -A QMI_SP_FWD -i "$host" -s "$gateway/32" -o "$dev" -j ACCEPT || return 1
            iptables -A QMI_SP_FWD -i "$dev" -o "$host" -d "$gateway/32" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT || return 1
        done
        iptables -A QMI_SP_FWD -i br-lan -o qmspl -j ACCEPT && iptables -A QMI_SP_FWD -i qmspl -o br-lan -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT || return 1
        iptables -t nat -A QMI_SP_NAT -m comment --comment "$sp_marker" -j RETURN && iptables -A QMI_SP_FWD -m comment --comment "$sp_marker" -j RETURN || return 1
        iptables -t nat -C POSTROUTING -m comment --comment "$sp_marker" -j QMI_SP_NAT 2>/dev/null || iptables -t nat -I POSTROUTING 1 -m comment --comment "$sp_marker" -j QMI_SP_NAT || return 1
        iptables -C FORWARD -m comment --comment "$sp_marker" -j QMI_SP_FWD 2>/dev/null || iptables -I FORWARD 1 -m comment --comment "$sp_marker" -j QMI_SP_FWD || return 1
        printf '%s\n' "$current" > "$QM_RUN/speedify-uplinks.json" || return 1
    fi
    lan=$(ip -j -4 route show dev br-lan | jq -r '.[]|select(.scope=="link" and .dst!="default")|.dst' | head -1)
    [ -z "$lan" ] || ip netns exec "$sp_ns" ip route replace "$lan" via 10.253.239.1 dev lan0
}
sp_lan_off(){
    sp_route_owned || return 1
    ip rule del pref 890 iif br-lan lookup 51039 2>/dev/null || true
    rm -f "$QM_RUN/speedify-lan-active"
}
sp_lan_sync(){
    local state=$1 cidr
    sp_route_owned || return 1
    if [ "$state" != CONNECTED ] || ! jq -e '.connect_requested==true' "$sp_config" >/dev/null 2>&1;then sp_lan_off;return;fi
    # Only authenticated/connected service gets LAN traffic. Disconnection falls
    # back to the router's native WAN policy; IPv6 remains on the native path.
    ip route replace table 51039 default via 10.253.239.2 dev qmspl || return 1
    # Private LAN/VPN destinations continue through the original policy rules,
    # including Tailscale's CGNAT range and private ZeroTier subnets.
    for cidr in 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 224.0.0.0/4;do
        ip route replace throw "$cidr" table 51039 || return 1
    done
    cidr=$(ip -j -4 route show dev br-lan | jq -r '.[]|select(.scope=="link" and .dst!="default")|.dst' | head -1)
    [ -z "$cidr" ] || ip route replace table 51039 "$cidr" dev br-lan || return 1
    ip -j rule show | jq -e 'any(.[];.priority==890)' >/dev/null || ip rule add pref 890 iif br-lan lookup 51039 || return 1
    touch "$QM_RUN/speedify-lan-active"
}
sp_start(){
    local spec n=0
    sp_installed && sp_ns_setup && sp_reconcile || return 1
    if ! sp_running;then
        spec=$(jq -cn --arg root "$QM_ROOT" --arg ns "$sp_ns" '{name:"qmi-speedify",instances:{worker:{command:["ip","netns","exec",$ns,"/bin/sh",$root+"/speedify-run.sh","daemon"],respawn:["3600","5","3"],stdout:false,stderr:false}}}')
        ubus call service set "$spec" >/dev/null || return 1
    fi
    until sp_cli state >/dev/null;do n=$((n+1));[ "$n" -lt 4 ] || return 1;sleep 1;done
    # Known-good UDP path; the vendor's optional TCP PEP requires absent BBR.
    sp_cli startupconnect off >/dev/null && sp_cli devicerole router >/dev/null || return 1
    # Some settings are account-locked until the router is activated. Enforce
    # UDP/PEP-off again before permitting a connection, after activation.
    sp_cli pep off >/dev/null || true
    sp_cli transport udp >/dev/null || true
    sp_cli privacy apiProtection on >/dev/null || true
    sp_cli log daemon 262144 2 3 warn >/dev/null || true
    spec=$(jq -cn --arg root "$QM_ROOT" '{name:"qmi-speedify-monitor",instances:{worker:{command:["/bin/sh",$root+"/speedify-monitor.sh"],respawn:["3600","5","3"],stdout:false,stderr:false}}}')
    # Reload helper functions after a QManager update without restarting VPN.
    ubus call service delete '{"name":"qmi-speedify-monitor"}' >/dev/null 2>&1 || true
    ubus call service set "$spec" >/dev/null || return 1
    if sp_gui_installed && [ -f "$QM_ROOT/speedify-web-native.sh" ];then
        . "$QM_ROOT/speedify-web-native.sh"
        spweb_bind || return 1
    fi
}
sp_stop(){
    local spec pid n=0
    sp_lan_off || return 1
    sp_cli disconnect >/dev/null 2>&1 || true
    pid=$(ubus call service list '{"name":"qmi-speedify"}' 2>/dev/null | jq -r '.["qmi-speedify"].instances.worker.pid//empty')
    for spec in qmi-speedify-monitor qmi-speedify;do ubus call service delete "{\"name\":\"$spec\"}" >/dev/null 2>&1 || true;done
    # Do not report Stopped while the old daemon still owns its local API port.
    case "$pid" in ''|*[!0-9]*) ;;*) while kill -0 "$pid" 2>/dev/null;do n=$((n+1));[ "$n" -lt 70 ] || return 1;sleep 0.1;done;;esac
}
# jq may return success with no output on an empty stream. Always emit one
# typed value before passing any optional cache/config content to --argjson.
sp_read_json(){
    local value
    if value=$(jq -cs --arg kind "$2" --argjson fallback "$3" 'if length==1 and (.[0]|type)==$kind then .[0] else $fallback end' "$1" 2>/dev/null);then printf '%s\n' "$value"
    else printf '%s\n' "$3";fi
}
sp_install_running(){ ubus call service list '{"name":"qmi-speedify-install"}' 2>/dev/null | jq -e '.["qmi-speedify-install"].instances.worker.running==true' >/dev/null; }
sp_collect_status(){
    local state=null adapters='[]' settings=null account=null file
    if sp_installed && sp_running && state=$(sp_cli state);then
        adapters=$(sp_cli show adapters | jq -ces 'if length==1 and (.[0]|type)=="array" then .[0] else [] end|map({adapterID,description,state,priority,localIp,localIP,dataUsage:{usageDaily:.dataUsage.usageDaily,usageMonthly:.dataUsage.usageMonthly}})') || adapters='[]'
        settings=$(sp_cli show settings | jq -ces 'if length==1 and (.[0]|type)=="object" then .[0]|{bondingMode,transportMode,startupConnect,pep,enableDefaultRoute} else null end') || settings=null
        account=$(sp_cli show user | jq -ces 'if length==1 and (.[0]|type)=="object" then .[0]|{email,isAutoAccount,bytesAvailable,bytesUsed,dataPeriodEnd,action} else null end') || account=null
    else state=null;fi
    state=$(printf '%s' "$state" | jq -cs 'if length==1 and (.[0]|type)=="object" then .[0] else {} end') || state='{}'
    file=$(mktemp "$QM_RUN/speedify-live.XXXXXX") || return 1
    if jq -n --argjson state "$state" --argjson adapters "$adapters" --argjson settings "$settings" --argjson account "$account" --argjson now "$(cut -d. -f1 /proc/uptime)" '{state:($state.state//"UNAVAILABLE"),adapters:$adapters,settings:$settings,account:$account,read_mono:$now}' > "$file" && mv "$file" "$QM_RUN/speedify-live.json";then return 0
    else rm -f "$file";return 1;fi
}
sp_status(){
    local gui=false gui_running=false installed=false running=false live job uplinks config meta ipv6cell=false network_error=false active=false install_running=false
    sp_installed && installed=true
    sp_gui_installed && gui=true
    ubus call service list '{"name":"qmi-speedify-web"}' 2>/dev/null | jq -e '.["qmi-speedify-web"].instances.web.running==true' >/dev/null && gui_running=true
    sp_running && running=true
    sp_install_running && install_running=true
    live=$(sp_read_json "$QM_RUN/speedify-live.json" object '{}')
    job=$(sp_read_json "$QM_RUN/speedify-job.json" object '{}')
    uplinks=$(sp_read_json "$QM_RUN/speedify-uplinks.json" object '{}')
    config=$(sp_read_json "$sp_config" object '{}')
    meta=$(sp_read_json "$sp_meta" object '{}')
    [ ! -f "$QM_RUN/speedify-lan-active" ] || active=true
    ip -j -6 route show table all | jq -e 'any(.[];.dst=="default" and (.dev//""|startswith("rmnet_data")))' >/dev/null && ipv6cell=true
    [ ! -f "$QM_RUN/speedify-network-error" ] || network_error=true
    jq -n --argjson gui "$gui" --argjson gui_running "$gui_running" --argjson installed "$installed" --argjson running "$running" --argjson install_running "$install_running" --argjson live "$live" --argjson now "$(cut -d. -f1 /proc/uptime)" --argjson wall "$(date +%s)" --argjson job "$job" --argjson active "$active" --argjson uplinks "$uplinks" --argjson ipv6cell "$ipv6cell" --argjson network_error "$network_error" --argjson config "$config" --argjson meta "$meta" '
      def text:if type=="string" then . else null end;
      def object:if type=="object" then . else null end;
      def number:if type=="number" then . else null end;
      ($uplinks.cell|object|.dev|text) as $cell |
      ($uplinks.wifi|object|.dev|text) as $wifi |
      ($live.read_mono|if type=="number" then . else null end) as $read |
      ($job.updated_at|if type=="number" then . else 0 end) as $at |
      (if $job.status=="running" and $install_running==false and ($at==0 or $wall-$at>30 or $at>$wall) then {status:"error",message:"The previous Speedify installation was interrupted. Retry Install Speedify."} else $job end) as $job |
      {success:true,gui_installed:$gui,gui_running:$gui_running,gui_port:224,installed:$installed,running:$running,install_running:$install_running,
       state:(if $running then ($live.state|text)//"STARTING" else "STOPPED" end),stale:($read==null or $read>$now or $now-($read//0)>30),
       adapters:($live.adapters|if type=="array" then map(select(type=="object" and (.adapterID|type)=="string")|{adapterID,description:(.description|text),state:(.state|text),priority:(.priority|text),dataUsage:{usageDaily:(.dataUsage|object|.usageDaily|number),usageMonthly:(.dataUsage|object|.usageMonthly|number)}}) else [] end),
       settings:($live.settings|object),account:($live.account|object|if .==null then null else {email:(.email|text),isAutoAccount,bytesAvailable,bytesUsed,dataPeriodEnd,action} end),job:(if ($job|length)>0 then {status:($job.status|text)//"unknown",message:($job.message|text)//"Installation status details are unavailable."} else null end),lan_ipv4_bonded:$active,network_error:$network_error,
       cellular_ipv6_only:($ipv6cell and $cell==null),boot_enabled:($config.boot_enabled==true),uplinks:{cellular:$cell,wifi:$wifi},version:($meta.version|text)//"Unavailable",ipv6:"native",scope:"br-lan IPv4",license_required:"Speedify Router License",
       note:"Speedify runs in its own network namespace. IPv6 stays on the native WAN. Router services and router DNS remain native. When the tunnel is disconnected, LAN IPv4 falls back to the native WAN."}'
}
