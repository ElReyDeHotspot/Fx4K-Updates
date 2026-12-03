#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/wifiwan-native.sh"
action=${1:-resume}
case "$action" in connect|resume) ;; *) exit 2;; esac
exec 9>"$QM_RUN/wifi-wan-worker.lock"
n=0;until flock -n 9;do n=$((n+1));[ "$n" -lt 40 ] || exit 1;sleep 0.5;done
printf '%s\n' "$$" > "$QM_RUN/wifi-wan-worker.pid"
established=false
cleanup(){
    for child in "${ww_event_pid:-}" "${ww_monitor_pid:-}";do [ -z "$child" ] || { kill "$child" 2>/dev/null;wait "$child" 2>/dev/null; };done
    rm -f "$QM_RUN/wifi-wan-route-events"
    ww_proxy_stop;ww_route_clear
    if [ "$action" = connect ] && [ "$established" != true ];then
        ww_disable_runtime >/dev/null 2>&1 || true
        if [ -s "$ww_config" ];then jq '.enabled=false' "$ww_config" > "$ww_config.new" && mv "$ww_config.new" "$ww_config";fi
        if ! jq -e '.phase=="failed"' "$ww_state" >/dev/null 2>&1;then ww_write failed 'Wi-Fi setup stopped before verification. Previous settings were restored.';fi
    fi
    rm -f "$QM_RUN/wifi-wan-worker.pid" "$ww_request"
}
trap cleanup EXIT
trap 'exit 0' HUP INT TERM
exec 8>"$QM_RUN/deploy.lock";exec 7>"$QM_RUN/network-write.lock"
n=0;until flock -n 8 && flock -n 7;do n=$((n+1));[ "$n" -lt 30 ] || exit 1;sleep 1;done
native_identity_guard && ww_capable || exit 1
if [ "$action" = connect ];then
    ww_write starting 'Configuring the 5 GHz Wi-Fi client.'
    if [ -s "$ww_backup" ];then ww_disable_runtime || exit 1;fi
    mv "$ww_request" "$ww_config" && chmod 600 "$ww_config" || exit 1
    if ! ww_apply;then ww_disable_runtime;ww_write failed 'Wi-Fi setup failed; previous WAN settings were restored.';exit 1;fi
fi
jq -e '.enabled==true' "$ww_config" >/dev/null || exit 0
if [ "$action" = resume ];then ww_station_start resume || exit 1;exec 7>&-;exec 8>&-;fi
ww_write associating 'Joining the saved Wi-Fi network and waiting for DHCP.'
n=0
while :;do
    data=$(ubus call network.interface.wanwlan status '{}' 2>/dev/null) || data='{}'
    address=$(printf '%s' "$data" | jq -er 'select(.up==true and .l3_device=="qmwan0")|.["ipv4-address"][0].address') || address=''
    if [ -n "$address" ];then break;fi
    n=$((n+1));if [ "$n" -ge 45 ];then
        if [ "$action" = resume ];then n=0;ww_write reconnecting 'Saved Wi-Fi is unavailable. Waiting for it to return.'
        else ww_write failed 'Could not join Wi-Fi or obtain an address. Check the password and signal; previous WAN settings were restored.';exit 1;fi
    fi
    if [ "$((n%5))" = 0 ];then ww_write associating 'Joining the saved Wi-Fi network and waiting for DHCP.';fi
    sleep 2
done
prefix=$(printf '%s' "$data" | jq -er '.["ipv4-address"][0].mask') || exit 1
gateway=$(printf '%s' "$data" | jq -er '[(.route[]?,.inactive.route[]?)|select(.target=="0.0.0.0")][0].nexthop') || exit 1
if ww_overlap "$address" "$prefix";then ww_disable_runtime;ww_write failed 'The upstream Wi-Fi subnet overlaps this router’s LAN. Use a different upstream subnet; previous settings were restored.';exit 1;fi
servers=$(printf '%s' "$data" | jq -r '[.["dns-server"][]?|select(contains(":")|not)]|join(" ")')
ww_write testing 'Checking Internet access over Wi-Fi.'  "$address"
if ! ww_route_proxy "$address" "$prefix" "$gateway" "$servers";then ww_disable_runtime;ww_write failed 'Could not create the private Wi-Fi download route. Previous settings were restored.';exit 1;fi
verified=false
for attempt in 1 2 3 4 5;do
    sleep 2
    ww_route_proxy "$address" "$prefix" "$gateway" "$servers" || continue
    if curl -q -4 --noproxy '' --proxy http://127.0.0.1:8889 --proto '=https' -fsS -o /dev/null --connect-timeout 5 --max-time 12 https://example.com/;then verified=true;break;fi
done
if [ "$verified" != true ];then
    ww_disable_runtime;ww_write failed 'Wi-Fi joined, but Internet verification failed. Previous WAN settings were restored.';exit 1
fi
/etc/init.d/mwan3 restart >/dev/null 2>&1 || true
ww_route_proxy "$address" "$prefix" "$gateway" "$servers" || exit 1
ww_write online 'Wi-Fi Internet verified. Ready for eSIM downloads.' "$address"
established=true
exec 7>&-;exec 8>&-
rm -f "$QM_RUN/wifi-wan-route-events";mkfifo -m 600 "$QM_RUN/wifi-wan-route-events"
ip -4 monitor route > "$QM_RUN/wifi-wan-route-events" 9>&- & ww_event_pid=$!
(ww_watch_routes < "$QM_RUN/wifi-wan-route-events") 9>&- & ww_monitor_pid=$!
ticks=0
while :;do
    sleep 10 9>&-
    data=$(ubus call network.interface.wanwlan status '{}' 2>/dev/null) || data='{}'
    next=$(printf '%s' "$data" | jq -er 'select(.up==true)|.["ipv4-address"][0].address') || next=''
    if [ -z "$next" ];then ww_write reconnecting 'Wi-Fi is reconnecting. eSIM downloads will wait until it is ready.';continue;fi
    servers=$(printf '%s' "$data" | jq -r '[.["dns-server"][]?|select(contains(":")|not)]|join(" ")')
    if [ -n "$next" ];then
        address=$next;prefix=$(printf '%s' "$data" | jq -r '.["ipv4-address"][0].mask');gateway=$(printf '%s' "$data" | jq -r '[(.route[]?,.inactive.route[]?)|select(.target=="0.0.0.0")][0].nexthop')
        ww_route_proxy "$address" "$prefix" "$gateway" "$servers" || { ww_write failed 'Wi-Fi address changed; reconnect Wi-Fi WAN to restore the private download route.';continue; }
    fi
    ticks=$((ticks+1))
    if [ "$ticks" -ge 3 ] || [ "$(jq -r .phase "$ww_state" 2>/dev/null)" != online ];then
        ticks=0
        if ! curl -q -4 --noproxy '' --proxy http://127.0.0.1:8889 --proto '=https' -fsS -o /dev/null --connect-timeout 5 --max-time 12 https://example.com/;then
            ww_write failed 'Wi-Fi remains joined, but its Internet check failed. Retrying.' "$address";continue
        fi
    fi
    ww_write online 'Wi-Fi connected; Internet is checked periodically.' "$address"
done
