#!/bin/sh
# QMI-INSEEGO-1: private service; ports.sh separately owns the recorded port migration.
set -eu
. /data/qmanager-inseego/native.sh
case "${1:-}" in
start|bind)
    if [ -f "$QM_ROOT/reboot-recorder-native.sh" ];then
        . "$QM_ROOT/reboot-recorder-native.sh"
        rr_install > "$QM_RUN/reboot-recorder-install.log" 2>&1 || true
    fi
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
    ssh_instances='{}'
    if [ -f "$QM_ROOT/ssh-web-native.sh" ];then
        . "$QM_ROOT/ssh-web-native.sh"
        if sshgw_capable;then
            ssh_ifaces=$(jq -cn --arg tail "$tail_address" --argjson zero "$zt_addresses" '["br-lan"]+(if $tail!="" then ["qmi-ts0"] else [] end)+[$zero[].interface|select(type=="string")]|unique')
            if sshgw_rules "$ssh_ifaces";then
                ssh_command=$(jq -cn --arg bin "$QM_ROOT/bin/ssh-web" --arg target "$address:$(sshgw_ssh_port)" --arg origin "$port" --arg lan "$address" --arg tail "$tail_address" --argjson zero "$zt_addresses" --argjson gateway "$sshgw_port" \
                  '[$bin,"-target",$target,"-origin-port",$origin,"-listen",("127.0.0.1:"+($gateway|tostring)),"-listen",($lan+":"+($gateway|tostring))]+(if $tail!="" then ["-listen",($tail+":"+($gateway|tostring))] else [] end)+[$zero[]|"-listen",((if .family=="inet6" then "["+.address+"]" else .address end)+":"+($gateway|tostring))]')
                ssh_instances=$(jq -cn --argjson command "$ssh_command" '{sshweb:{command:$command,env:{GOMEMLIMIT:"32MiB",GOMAXPROCS:"1"},respawn:[3600,5,3],stdout:false,stderr:false}}')
            fi
        fi
    fi
    spec=$(jq -n --arg port "$port" --arg root "$QM_ROOT" --arg bind "$address:$port" --arg tail "$tail_address" --argjson zero "$zt_addresses" --argjson ssh "$ssh_instances" '{name:"qmanager-inseego",instances:({
      web:{command:(["/usr/sbin/uhttpd","-f","-h",($root+"/www"),"-r","QManager for Inseego","-x","/cgi-bin","-p",$bind,"-p",("127.0.0.1:"+$port),"-t","120","-T","90","-n","10","-N","100"] + (if $tail!="" then ["-p",$tail+":"+$port] else [] end) + [$zero[]|"-p",((if .family=="inet6" then "["+.address+"]" else .address end)+":"+$port)]),respawn:[3600,5,3],stdout:false,stderr:true},
      native:{command:["/bin/sh",($root+"/poller.sh")],respawn:[3600,5,3],stdout:false,stderr:true}
    }+$ssh)}')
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
    if [ -f "$QM_ROOT/speedify-native.sh" ] && [ -f "$QM_ROOT/config/speedify.json" ];then
        . "$QM_ROOT/speedify-native.sh"
        if { [ "$1" = start ] && jq -e '.boot_enabled==true' "$sp_config" >/dev/null; } || { [ "$1" = bind ] && sp_running; };then
            . "$QM_ROOT/network.sh"
            command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/speedify-resume.sh"]')
            net_spawn qmi-speedify-resume "$command" || true
        fi
    fi
    if [ -f "$QM_ROOT/speedify-web-native.sh" ];then
        . "$QM_ROOT/speedify-native.sh"
        . "$QM_ROOT/speedify-web-native.sh"
        if sp_gui_installed;then spweb_bind > "$QM_RUN/speedify-web-bind.log" 2>&1 || true;fi
    fi
    if [ -f "$QM_ROOT/sqm-native.sh" ] && [ -f "$QM_ROOT/config/sqm.json" ] && jq -e '.enabled==true' "$QM_ROOT/config/sqm.json" >/dev/null;then
        if [ "$1" = bind ] || jq -e '.boot==true' "$QM_ROOT/config/sqm.json" >/dev/null;then
            . "$QM_ROOT/network.sh"
            command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/sqm-worker.sh"]')
            if jq -e '.mode=="adaptive"' "$QM_ROOT/config/sqm.json" >/dev/null && [ -f "$QM_ROOT/sqm-adaptive.sh" ];then
                . "$QM_ROOT/sqm-native.sh"
                sqm_adaptive_start_worker || true
            else net_spawn qmi-sqm "$command" || true;fi
        fi
    fi
    if [ -f "$QM_ROOT/firmware-ota-default.sh" ];then
        . "$QM_ROOT/firmware-ota-native.sh"
        if ! ota_default_applied;then
            spec=$(jq -cn --arg root "$QM_ROOT" '{name:"qmi-firmware-ota-default",instances:{worker:{command:["/bin/sh",$root+"/firmware-ota-default.sh"],stdout:false,stderr:false}}}')
            ubus call service set "$spec" >/dev/null || true
        fi
    fi
    if [ -f "$QM_ROOT/opkg-maintenance.sh" ];then
        . "$QM_ROOT/network.sh"
        command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/opkg-maintenance.sh"]')
        net_spawn qmi-opkg-maintenance "$command" || true
    fi
    if [ -f "$QM_ROOT/live-traffic-resume.sh" ];then
        . "$QM_ROOT/network.sh"
        command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/live-traffic-resume.sh"]')
        net_spawn qmi-live-traffic-resume "$command" || true
    fi
    if [ -f "$QM_ROOT/dns-native.sh" ] && [ -f "$QM_ROOT/config/manual-dns.json" ];then
        . "$QM_ROOT/network.sh"
        command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/dns-worker.sh","resume"]')
        net_spawn qmi-manual-dns "$command" || true
    fi
    if [ -f "$QM_ROOT/wireguard-resume.sh" ];then
        . "$QM_ROOT/network.sh"
        boot_mode=bind;[ "$1" != start ] || boot_mode=boot
        command=$(jq -cn --arg root "$QM_ROOT" --arg mode "$boot_mode" '["/bin/sh",$root+"/wireguard-resume.sh",$mode]')
        net_spawn qmi-wireguard-resume "$command" || true
    fi
    if [ -f "$QM_ROOT/fx4k-auto-monitor.sh" ];then
        . "$QM_ROOT/fx4k-update-native.sh"
        fx4k_auto_bind > "$QM_RUN/fx4k-auto-bind.log" 2>&1 || true
    fi
    ;;
stop)
    services=$(ubus call service list '{"name":"qmanager-inseego"}') || exit 1
    printf '%s' "$services" | jq -e 'type=="object"' >/dev/null || exit 1
    if printf '%s' "$services" | jq -e 'has("qmanager-inseego")' >/dev/null;then
        ubus call service delete '{"name":"qmanager-inseego"}'
    fi;;
*) echo 'Usage: service.sh start|bind|stop'; exit 2;;
esac
