#!/bin/sh
# QMI-INSEEGO-1: private service; ports.sh separately owns the recorded port migration.
set -eu
. /data/qmanager-inseego/native.sh
case "${1:-}" in
start|bind)
    n=0; address=''
    while [ -z "$address" ]; do
        address=$(ip -o -4 addr show br-lan 2>/dev/null | awk '{print $4}' | cut -d/ -f1)
        [ -n "$address" ] && break
        n=$((n+1)); [ "$n" -lt 120 ] || exit 1; sleep 1
    done
    case "$address" in ''|*[!0-9.]*) exit 1;; esac
    tail_address=$(ip -o -4 addr show qmi-ts0 2>/dev/null | awk '{print $4}' | cut -d/ -f1)
    case "$tail_address" in *[!0-9.]*) exit 1;; esac
    zt_addresses=$(jq -ce 'select(type=="array")|unique_by([.family,.address])' "$QM_RUN/zerotier-access.json" 2>/dev/null) || zt_addresses='[]'
    port=8080
    if [ -f "$QM_ROOT/config/web-ports.json" ]; then
        jq -e '.marker=="QMI-INSEEGO-1" and .qmanager==80 and .stock_entry==8080' "$QM_ROOT/config/web-ports.json" >/dev/null
        port=80
    fi
    spec=$(jq -n --arg port "$port" --arg root "$QM_ROOT" --arg bind "$address:$port" --arg tail "$tail_address" --argjson zero "$zt_addresses" '{name:"qmanager-inseego",instances:{
      web:{command:(["/usr/sbin/uhttpd","-f","-h",($root+"/www"),"-r","QManager for Inseego","-x","/cgi-bin","-p",$bind,"-p",("127.0.0.1:"+$port),"-t","120","-T","90","-n","10","-N","100"] + (if $tail!="" then ["-p",$tail+":"+$port] else [] end) + [$zero[]|"-p",((if .family=="inet6" then "["+.address+"]" else .address end)+":"+$port)]),respawn:[3600,5,3],stdout:false,stderr:true},
      native:{command:["/bin/sh",($root+"/poller.sh")],respawn:[3600,5,3],stdout:false,stderr:true}
    }}')
    ubus call service set "$spec"
    if [ "$1" = start ] && [ -f "$QM_ROOT/config/ttl.json" ] && jq -e '.persistent==true' "$QM_ROOT/config/ttl.json" >/dev/null; then
        ttl=$(jq -r .ttl "$QM_ROOT/config/ttl.json"); hl=$(jq -r .hl "$QM_ROOT/config/ttl.json")
        sh "$QM_ROOT/ttl.sh" apply "$ttl" "$hl" 1 > "$QM_RUN/ttl-startup.log" 2>&1 || true
    fi
    if [ "$1" = start ]; then
        . "$QM_ROOT/network.sh"
        if ts_boot; then ts_start > "$QM_RUN/tailscale-startup.log" 2>&1 || true; fi
        if [ -f "$QM_ROOT/config/wifi-wan.json" ] && jq -e '.enabled==true' "$QM_ROOT/config/wifi-wan.json" >/dev/null;then
            command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/wifiwan-worker.sh","resume"]')
            net_spawn qmi-wifiwan "$command" || true
        fi
        if [ -f "$QM_ROOT/config/traffic.json" ] && jq -e '.mode!="off"' "$QM_ROOT/config/traffic.json" >/dev/null; then
            command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/traffic-worker.sh","resume"]')
            net_spawn qmi-traffic-resume "$command"
        fi
    fi
    # An update binds the web service without replaying boot actions. Replace
    # a running Wi-Fi proxy only when its helper changed (or it is absent).
    if [ "$1" = bind ] && [ -f "$QM_ROOT/config/wifi-wan.json" ] && jq -e '.enabled==true' "$QM_ROOT/config/wifi-wan.json" >/dev/null;then
        . "$QM_ROOT/network.sh"
        . "$QM_ROOT/wifiwan-native.sh"
        if ! ww_proxy_current;then
            command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/wifiwan-worker.sh","resume"]')
            net_spawn qmi-wifiwan "$command" || true
        fi
    fi
    if [ -f "$QM_ROOT/zerotier-native.sh" ];then
        . "$QM_ROOT/network.sh"
        . "$QM_ROOT/zerotier-native.sh"
        if [ "$1" = start ];then zt_resume >/dev/null 2>&1 || true
        elif zt_installed && zt_running && ! ubus call service list '{"name":"qmi-zerotier-monitor"}' | jq -e '.["qmi-zerotier-monitor"].instances.worker.running==true' >/dev/null;then
            command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/zerotier-monitor.sh"]')
            net_spawn qmi-zerotier-monitor "$command" || true
        fi
    fi
    ;;
stop) ubus call service delete '{"name":"qmanager-inseego"}';;
*) echo 'Usage: service.sh start|bind|stop'; exit 2;;
esac
