#!/bin/sh
ww_config=$QM_ROOT/config/wifi-wan.json
ww_backup=$QM_ROOT/state/wifi-wan-backup.json
ww_state=$QM_RUN/wifi-wan.json
ww_request=$QM_RUN/wifi-wan-request.json
ww_device=qmwan0
ww_proxy_service=qmi-wifiwan-proxy
ww_write() {
    jq -n --arg phase "$1" --arg message "$2" --arg ip "${3:-}" --argjson at "$(date +%s)" \
        '{phase:$phase,message:$message,ipv4:$ip,updated_at:$at}' > "$ww_state.new" && mv "$ww_state.new" "$ww_state"
}
ww_capable() {
    local c
    for c in iw wifi wpa_supplicant tinyproxy ubus uci ip curl; do command -v "$c" >/dev/null || return 1; done
    [ -x "$QM_ROOT/bin/wifi-psk" ]
}
ww_status() {
    local state configured networks
    state=$(cat "$ww_state" 2>/dev/null) || state='{}'
    if printf '%s' "$state" | jq -e '.phase=="starting" or .phase=="associating" or .phase=="testing"' >/dev/null &&
       [ "$(( $(date +%s)-$(printf '%s' "$state" | jq -r '.updated_at//0') ))" -gt 20 ] &&
       ! ubus call service list '{"name":"qmi-wifiwan"}' 2>/dev/null | jq -e '.["qmi-wifiwan"].instances.worker.running==true' >/dev/null;then
        state=$(printf '%s' "$state" | jq '.+{phase:"failed",message:"Wi-Fi setup was interrupted. Reconnect to try again."}')
    fi
    configured=$(jq '{enabled,ssid,credentials_saved:((.psk|length)==64)}' "$ww_config" 2>/dev/null) || configured='{"enabled":false,"ssid":"","credentials_saved":false}'
    networks=$(cat "$QM_RUN/wifi-wan-scan.json" 2>/dev/null) || networks='[]'
    jq -n --argjson state "$state" --argjson configured "$configured" --argjson networks "$networks" --argjson capable "$(ww_capable && echo true || echo false)" \
       '{success:true,capable:$capable,configured:$configured,job:$state,networks:$networks}'
}
ww_ready() {
    local address now at
    [ "$(jq -r .phase "$ww_state" 2>/dev/null)" = online ] || return 1
    now=$(date +%s);at=$(jq -r .updated_at "$ww_state")
    [ "$at" -le "$now" ] && [ "$((now-at))" -le 60 ] || return 1
    address=$(ubus call network.interface.wanwlan status '{}' 2>/dev/null | jq -er 'select(.up==true and .l3_device=="qmwan0")|.["ipv4-address"][0].address') || return 1
    [ -n "$address" ] && [ "$address" = "$(jq -r .ipv4 "$ww_state")" ] || return 1
    ip -4 route show table 4289 | grep -Eq '^default .*dev qmwan0' || return 1
    ubus call service list '{"name":"qmi-wifiwan-proxy"}' 2>/dev/null | jq -e '.["qmi-wifiwan-proxy"].instances.proxy.running==true' >/dev/null
}
ww_snapshot() {
    local result key value
    [ -s "$ww_backup" ] && return 0
    result='{}'
    for key in network.wanwlan.ifname network.wanwlan.device network.wanwlan.defaultroute network.wanwlan.metric network.wanwlan.peerdns mwan3.wanwlan.enabled; do
        value=$(uci -q get "$key") || value=''
        result=$(printf '%s' "$result" | jq --arg key "$key" --arg value "$value" '.[$key]=$value') || return 1
    done
    for key in $(uci -q show mwan3 | sed -n 's/^\(mwan3\.[A-Za-z0-9_]*\.metric\)=.*/\1/p'); do
        value=$(uci -q get "$key") || return 1
        result=$(printf '%s' "$result" | jq --arg key "$key" --arg value "$value" '.[$key]=$value') || return 1
    done
    printf '%s\n' "$result" > "$ww_backup.new" && chmod 600 "$ww_backup.new" && mv "$ww_backup.new" "$ww_backup"
}
ww_restore() {
    local key value
    if [ -s "$ww_backup" ]; then
        for key in $(jq -r 'keys[]' "$ww_backup"); do
            case "$key" in network.wanwlan.ifname|network.wanwlan.device|network.wanwlan.defaultroute|network.wanwlan.metric|network.wanwlan.peerdns|mwan3.wanwlan.enabled|mwan3.*.metric) ;; *) return 1;; esac
            value=$(jq -r --arg key "$key" '.[$key]' "$ww_backup")
            if [ -n "$value" ]; then uci set "$key=$value" || return 1;else uci -q delete "$key" || true;fi
        done
        uci commit network && uci commit mwan3 || return 1
        rm -f "$ww_backup"
    fi
}
ww_route_clear() {
    local old
    old=$(cat "$QM_RUN/wifi-wan-route-ip" 2>/dev/null) || old=''
    case "$old" in ''|*[!0-9.]*) ;; *) ip rule del priority 100 from "$old/32" table 4289 2>/dev/null || true;ip rule del priority 110 from "$old/32" unreachable 2>/dev/null || true;ip route flush table 4289 2>/dev/null || true;; esac
    ip route del default dev qmwan0 metric 25 2>/dev/null || true
    if [ -f "$QM_RUN/wifi-wan-route-dns" ];then
        for dns in $(cat "$QM_RUN/wifi-wan-route-dns");do
            case "$dns" in ''|*[!0-9.]*) continue;; esac
            ip rule del priority 101 to "$dns/32" table 4289 2>/dev/null || true
            ip rule del priority 102 to "$dns/32" unreachable 2>/dev/null || true
        done
    fi
    rm -f "$QM_RUN/wifi-wan-route-ip" "$QM_RUN/wifi-wan-route-dns"
}
ww_proxy_current() {
    local expected actual
    expected=$(sha256sum "$QM_ROOT/bin/wifi-psk" 2>/dev/null | awk '{print $1}')
    actual=$(cat "$QM_RUN/wifi-wan-proxy-helper-sha256" 2>/dev/null) || return 1
    [ -n "$expected" ] && [ "$expected" = "$actual" ] || return 1
    ubus call service list '{"name":"qmi-wifiwan-proxy"}' 2>/dev/null | jq -e '.["qmi-wifiwan-proxy"].instances.proxy.running==true' >/dev/null
}
ww_proxy_stop() { rm -f "$QM_RUN/wifi-wan-proxy-helper-sha256";ubus call service delete '{"name":"qmi-wifiwan-proxy"}' >/dev/null 2>&1 || true; }
ww_routes_refresh() {
    local address prefix gateway network table
    address=$1;prefix=$2;gateway=$3
    case "$address:$gateway:$prefix" in ''|*[!0-9.:]*) return 1;; esac
    [ "$prefix" -le 32 ] || return 1
    network=$(ipcalc.sh "$address/$prefix" | sed -n 's/^NETWORK=//p')
    case "$network" in ''|*[!0-9.]*) return 1;; esac
    ip route replace table 4289 "$network/$prefix" dev "$ww_device" src "$address" &&
    ip route replace table 4289 default via "$gateway" dev "$ww_device" src "$address" &&
    ip route replace default via "$gateway" dev "$ww_device" src "$address" metric 25 || return 1
    table=$(ip -4 rule show | awk '/iif qmwan0/ {for(i=1;i<NF;i++)if($i=="lookup"){print $(i+1);exit}}')
    case "$table" in ''|*[!0-9]*) ;; *) [ "$table" -lt 253 ] && ip route replace table "$table" default via "$gateway" dev "$ww_device" src "$address" metric 25;; esac
    return 0
}
ww_watch_routes() {
    local event data address prefix gateway
    while IFS= read -r event;do
        case "$event" in Deleted*' dev qmwan0'*) ;;
        *) continue;; esac
        sleep 0.1
        data=$(ubus call network.interface.wanwlan status '{}' 2>/dev/null) || continue
        address=$(printf '%s' "$data" | jq -er 'select(.up==true)|.["ipv4-address"][0].address') || continue
        [ "$address" = "$(cat "$QM_RUN/wifi-wan-route-ip" 2>/dev/null)" ] || continue
        prefix=$(printf '%s' "$data" | jq -r '.["ipv4-address"][0].mask')
        gateway=$(printf '%s' "$data" | jq -r '[(.route[]?,.inactive.route[]?)|select(.target=="0.0.0.0")][0].nexthop')
        ww_routes_refresh "$address" "$prefix" "$gateway" >/dev/null 2>&1 || true
    done
}
ww_route_proxy() {
    local address prefix gateway old spec network dns servers
    address=$1;prefix=$2;gateway=$3;servers=$4
    case "$address:$gateway" in *[!0-9.:]*) return 1;; esac
    case "$prefix" in ''|*[!0-9]*) return 1;; esac
    [ "$prefix" -le 32 ] || return 1
    [ -n "$servers" ] || return 1
    case "$servers" in *[!0-9.\ ]*) return 1;; esac
    old=$(cat "$QM_RUN/wifi-wan-route-ip" 2>/dev/null) || old=''
    network=$(ipcalc.sh "$address/$prefix" | sed -n 's/^NETWORK=//p')
    case "$network" in ''|*[!0-9.]*) return 1;; esac
    if [ "$(cat "$QM_RUN/wifi-wan-route-dns" 2>/dev/null)" = "$servers" ] && [ "$old" = "$address" ] && ww_proxy_current; then
        # Native DHCP/WAN hotplug can rebuild routing after the address event.
        ww_routes_refresh "$address" "$prefix" "$gateway"
        return
    fi
    ww_proxy_stop;ww_route_clear
    # Never overwrite a routing table belonging to another service.
    [ -z "$(ip route show table 4289 2>/dev/null)" ] || return 1
    network=$(ipcalc.sh "$address/$prefix" | sed -n 's/^NETWORK=//p')
    case "$network" in ''|*[!0-9.]*) return 1;; esac
    ww_routes_refresh "$address" "$prefix" "$gateway" || return 1
    ip rule add priority 100 from "$address/32" table 4289 || return 1
    ip rule add priority 110 from "$address/32" unreachable || return 1
    printf '%s\n' "$address" > "$QM_RUN/wifi-wan-route-ip"
    : > "$QM_RUN/wifi-wan-resolv.conf"
    printf '%s\n' "$servers" > "$QM_RUN/wifi-wan-route-dns"
    for dns in $servers;do
        ip rule add priority 101 to "$dns/32" table 4289 || return 1
        ip rule add priority 102 to "$dns/32" unreachable || return 1
        printf 'nameserver %s\n' "$dns" >> "$QM_RUN/wifi-wan-resolv.conf"
    done
    printf 'options timeout:2 attempts:2\n' >> "$QM_RUN/wifi-wan-resolv.conf"
    printf '%s\n' "$servers" > "$QM_RUN/wifi-wan-route-dns"
    cat > "$QM_RUN/wifi-wan-proxy.conf" <<EOF
User root
Group root
Port 8889
Listen 127.0.0.1
Bind $address
Timeout 180
MaxClients 8
Allow 127.0.0.1
ConnectPort 443
DisableViaHeader Yes
LogLevel Critical
LogFile "$QM_RUN/wifi-wan-proxy.log"
PidFile "$QM_RUN/wifi-wan-proxy.pid"
EOF
    chmod 600 "$QM_RUN/wifi-wan-proxy.conf"
    spec=$(jq -cn --arg helper "$QM_ROOT/bin/wifi-psk" --arg resolv "$QM_RUN/wifi-wan-resolv.conf" --arg config "$QM_RUN/wifi-wan-proxy.conf" '{name:"qmi-wifiwan-proxy",instances:{proxy:{command:[$helper,"--proxy",$resolv,$config],respawn:{threshold:3600,timeout:5,retry:3},stdout:false,stderr:false}}}') || return 1
    ubus call service set "$spec" >/dev/null || return 1
    sha256sum "$QM_ROOT/bin/wifi-psk" | awk '{print $1}' > "$QM_RUN/wifi-wan-proxy-helper-sha256"
}
ww_overlap() {
    # Compare connected prefixes without eval or regular-expression extensions in jq.
    local wifi_range lan_range lanip lanmask
    lanip=$(uci -q get network.lan.ipaddr);lanmask=$(uci -q get network.lan.netmask)
    case "$1:$2:$lanip:$lanmask" in *[!0-9./:]*|'') return 0;; esac
    wifi_range=$(ipcalc.sh "$1/$2" | sed -n 's/^NETWORK=//p;s/^BROADCAST=//p') || return 0
    lan_range=$(ipcalc.sh "$lanip" "$lanmask" | sed -n 's/^NETWORK=//p;s/^BROADCAST=//p') || return 0
    [ "$(printf '%s\n' "$wifi_range" | wc -l)" = 2 ] && [ "$(printf '%s\n' "$lan_range" | wc -l)" = 2 ] || return 0
    printf '%s\n%s\n' "$wifi_range" "$lan_range" | awk 'function number(s,a){split(s,a,".");return a[1]*16777216+a[2]*65536+a[3]*256+a[4]}{v[NR]=number($0)}END{exit !(v[1]<=v[4] && v[3]<=v[2])}'
}
ww_station_start() {
    local mode ssid psk hex spec
    mode=$1
    if [ "$mode" = resume ] && ip link show qmwan0 >/dev/null 2>&1 && ubus call service list '{"name":"qmi-wifiwan-station"}' | jq -e '.["qmi-wifiwan-station"].instances.station.running==true' >/dev/null;then return 0;fi
    if ip link show qmwan0 >/dev/null 2>&1 && [ ! -f "$QM_RUN/wifi-wan-interface-owned" ];then return 1;fi
    ubus call service delete '{"name":"qmi-wifiwan-station"}' >/dev/null 2>&1 || true
    ssid=$(jq -er '.ssid' "$ww_config");psk=$(jq -er '.psk' "$ww_config")
    [ "${#psk}" = 64 ] || return 1
    case "$psk" in *[!0-9a-f]*) return 1;; esac
    if ! ip link show qmwan0 >/dev/null 2>&1;then iw phy phy2 interface add qmwan0 type managed || return 1;fi
    touch "$QM_RUN/wifi-wan-interface-owned"
    ip link set qmwan0 up || return 1
    hex=$(printf '%s' "$ssid" | od -An -v -tx1 | tr -d ' \n')
    cat > "$QM_RUN/wifi-wan-station.conf" <<EOF
ctrl_interface=$QM_RUN/wifi-wan-control
update_config=0
p2p_disabled=1
network={
 ssid=$hex
 psk=$psk
 key_mgmt=WPA-PSK
 proto=RSN
 ieee80211w=1
 scan_ssid=1
}
EOF
    chmod 600 "$QM_RUN/wifi-wan-station.conf";unset psk
    spec=$(jq -cn --arg config "$QM_RUN/wifi-wan-station.conf" '{name:"qmi-wifiwan-station",instances:{station:{command:["/usr/sbin/wpa_supplicant","-D","nl80211","-i","qmwan0","-c",$config],respawn:{threshold:3600,timeout:5,retry:3},stdout:false,stderr:false}}}')
    ubus call service set "$spec" >/dev/null || return 1
    ifup wanwlan >/dev/null 2>&1
}
ww_disable_runtime() {
    ww_proxy_stop;ww_route_clear
    ubus call service delete '{"name":"qmi-wifiwan-station"}' >/dev/null 2>&1 || true
    ifdown wanwlan >/dev/null 2>&1 || true
    if [ -f "$QM_RUN/wifi-wan-interface-owned" ];then iw dev qmwan0 del >/dev/null 2>&1 || true;rm -f "$QM_RUN/wifi-wan-interface-owned";fi
    ww_restore || return 1
    ubus call network reload '{}' >/dev/null || return 1
    /etc/init.d/mwan3 restart >/dev/null 2>&1 || return 1
}
ww_apply() {
    local key value
    ww_snapshot || return 1
    uci set network.wanwlan.device=qmwan0 || return 1
    uci -q delete network.wanwlan.ifname || true
    uci set network.wanwlan.defaultroute=1 && uci set network.wanwlan.metric=25 && uci set network.wanwlan.peerdns=1 || return 1
    for key in $(jq -r 'keys[]' "$ww_backup"); do
        case "$key" in mwan3.*.metric)
            case "$key" in *_v6.metric|mwan3.m_wanwlan.metric) continue;; esac
            value=$(jq -r --arg key "$key" '.[$key]' "$ww_backup")
            case "$value" in ''|*[!0-9]*) return 1;; esac
            uci set "$key=$((value+1))" || return 1;;
        esac
    done
    uci set mwan3.wanwlan.enabled=1 && uci set mwan3.m_wanwlan.metric=1 || return 1
    uci commit network && uci commit mwan3 || return 1
    ubus call network reload '{}' >/dev/null || return 1
    ww_station_start connect
}
ww_scan() {
    local created=false pid timer rc
    if ! ip link show "$ww_device" >/dev/null 2>&1; then
        iw phy phy2 interface add "$ww_device" type managed || return 1
        created=true
    fi
    ip link set "$ww_device" up || { [ "$created" != true ] || iw dev "$ww_device" del;return 1; }
    iw dev "$ww_device" scan > "$QM_RUN/wifi-wan-scan.raw" 2>/dev/null & pid=$!
    (sleep 20;kill "$pid" 2>/dev/null) 7>&- 8>&- 9>&- >/dev/null 2>&1 & timer=$!
    wait "$pid";rc=$?;kill "$timer" 2>/dev/null;wait "$timer" 2>/dev/null
    if [ "$created" = true ]; then iw dev "$ww_device" del >/dev/null 2>&1 || true;fi
    [ "$rc" = 0 ] || { rm -f "$QM_RUN/wifi-wan-scan.raw";return 1; }
    awk 'function emit(){if(ssid!="" && psk)printf "%s\t%s\t%s\n",ssid,signal,freq} /^BSS /{emit();ssid="";psk=0} /freq:/{freq=$2} /signal:/{signal=$2} /^[ \t]*SSID:/{ssid=$0;sub(/^[ \t]*SSID: ?/,"",ssid)} /Authentication suites:/&&/PSK/{psk=1} END{emit()}' "$QM_RUN/wifi-wan-scan.raw" |
      jq -Rn '[inputs|split("\t")|select(length==3)|{ssid:.[0],signal:(.[1]|tonumber),frequency:(.[2]|tonumber),security:"wpa2"}]|sort_by(.ssid)|group_by(.ssid)|map(max_by(.signal))|sort_by(.signal)|reverse' > "$QM_RUN/wifi-wan-scan.json.new" || return 1
    mv "$QM_RUN/wifi-wan-scan.json.new" "$QM_RUN/wifi-wan-scan.json"
    rm -f "$QM_RUN/wifi-wan-scan.raw"
}
