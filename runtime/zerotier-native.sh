#!/bin/sh
# Own private client only; the management token never leaves stdin.
zt_bin=$QM_ROOT/bin/zerotier-one
zt_meta=$QM_ROOT/zerotier.json
zt_config=$QM_ROOT/config/zerotier.json
zt_home=$QM_ROOT/state/zerotier
zt_access=$QM_RUN/zerotier-access.json
zt_marker=QMI-INSEEGO-ZEROTIER-1
zt_port=39994
# The access monitor briefly uses the shared locks while rebinding listeners.
# Wait through that short handoff; a real deployment still fails boundedly.
zt_lock(){ local fd=$1 n=0;until flock -n "$fd";do n=$((n+1));[ "$n" -lt 30 ] || return 1;sleep 0.1;done; }
zt_owned(){
    [ ! -L "$zt_home" ] && [ -d "$zt_home" ] && [ "$(stat -c %u "$zt_home")" = 0 ] &&
      [ ! -L "$zt_home/$zt_marker" ] && [ "$(cat "$zt_home/$zt_marker" 2>/dev/null)" = 1 ]
}
zt_installed(){ zt_owned && jq -e '.schema==1 and .installed==true' "$zt_config" >/dev/null 2>&1; }
zt_local_valid(){
    [ ! -L "$zt_home/local.conf" ] && jq -e '.settings|.primaryPort==39994 and .allowSecondaryPort==false and .portMappingEnabled==false and .allowManagementFrom==["127.0.0.1/32"] and .softwareUpdate=="disable"' "$zt_home/local.conf" >/dev/null 2>&1
}
zt_capable(){
    [ -c /dev/net/tun ] && [ -x "$zt_bin" ] && [ ! -L "$zt_bin" ] &&
      [ "$(sha256sum "$zt_bin" | cut -d' ' -f1)" = "$(jq -r .sha256 "$zt_meta")" ]
}
zt_rpc(){
    local token method path
    method=$1;path=$2
    zt_owned && [ ! -L "$zt_home/authtoken.secret" ] || return 1
    token=$(cat "$zt_home/authtoken.secret" 2>/dev/null) || return 1
    case "$token" in ''|*[!A-Za-z0-9]*) return 1;;esac
    [ "${#token}" -le 256 ] || return 1
    if [ "$#" = 3 ];then
        printf 'header = "X-ZT1-Auth: %s"\n' "$token" | curl -q --config - --noproxy '*' -fsS --connect-timeout 2 --max-time 4 -X "$method" -H 'Content-Type: application/json' --data-binary "$3" "http://127.0.0.1:$zt_port$path" 2>/dev/null
    else
        printf 'header = "X-ZT1-Auth: %s"\n' "$token" | curl -q --config - --noproxy '*' -fsS --connect-timeout 2 --max-time 4 -X "$method" "http://127.0.0.1:$zt_port$path" 2>/dev/null
    fi
}
zt_running(){ ubus call service list '{"name":"qmi-zerotier"}' 2>/dev/null | jq -e '.["qmi-zerotier"].instances.worker.running==true' >/dev/null; }
zt_web_port(){ if jq -e '.marker=="QMI-INSEEGO-1" and .qmanager==80' "$QM_ROOT/config/web-ports.json" >/dev/null 2>&1;then echo 80;else echo 8080;fi; }
zt_status(){
    local installed=false running=false readable=false boot=false info='{}' networks='[]' peers='[]' access='[]' startup='{}'
    zt_installed && installed=true
    jq -e '.boot_enabled==true' "$zt_config" >/dev/null 2>&1 && boot=true
    if [ "$installed" = true ] && zt_running;then
        running=true
        if info=$(zt_rpc GET /status) && printf '%s' "$info" | jq -e '(.address|type)=="string" and (.online|type)=="boolean"' >/dev/null;then
            readable=true
            networks=$(zt_rpc GET /network | jq -ce 'select(type=="array")|map({id,name,status,type,portDeviceName,assignedAddresses,allowManaged,allowGlobal,allowDefault,allowDNS})') || { networks='[]';readable=false; }
            peers=$(zt_rpc GET /peer | jq -c 'map({address,role,latency,direct:any(.paths[]?;.active==true)})') || peers='[]'
        else info='{}';fi
    fi
    access=$(jq -ce 'select(type=="array")' "$zt_access" 2>/dev/null) || access='[]'
    startup=$(jq -ce 'select(type=="object")|{phase,message,updated_at}' "$QM_RUN/zerotier-startup.json" 2>/dev/null) || startup='{}'
    [ -n "$startup" ] || startup='{}'
    jq -n --argjson installed "$installed" --argjson running "$running" --argjson readable "$readable" --argjson boot "$boot" --argjson startup "$startup" --argjson info "$info" --argjson networks "$networks" --argjson peers "$peers" --argjson access "$access" --argjson port "$(zt_web_port)" --slurpfile meta "$zt_meta" \
      '{success:true,installed:$installed,daemon_running:$running,readable:$readable,boot_enabled:$boot,boot_startup:$startup,available_version:$meta[0].version,version:($info.version//null),node_id:($info.address//null),online:($info.online//null),networks:$networks,networks_known:$readable,peers:$peers,web_addresses:$access,web_port:$port}'
}
zt_boot_enabled(){ zt_installed && jq -e '.boot_enabled==true' "$zt_config" >/dev/null 2>&1; }
zt_save(){
    local boot=$1 new
    case "$boot" in true|false) ;; *) return 1;;esac
    [ ! -L "$zt_config" ] || return 1
    new=$(mktemp "$QM_ROOT/config/.zerotier.XXXXXXXX") || return 1
    jq -n --argjson boot "$boot" '{schema:1,installed:true,boot_enabled:$boot}' > "$new" && chmod 600 "$new" || { rm -f "$new";return 1; }
    # Flush the new data before rename, then the rename before acknowledging
    # the setting. A reboot immediately after saving must keep this choice.
    sync && mv "$new" "$zt_config" && sync || { rm -f "$new";return 1; }
    jq -e --argjson boot "$boot" '.schema==1 and .installed==true and .boot_enabled==$boot' "$zt_config" >/dev/null
}
zt_cancel_startup(){
    ubus call service delete '{"name":"qmi-zerotier-startup"}' >/dev/null 2>&1 || true
    zt_boot_write cancelled 'Automatic startup was cancelled by a manual action.'
}
zt_boot_write(){
    jq -n --arg phase "$1" --arg message "$2" --argjson at "$(date +%s)" '{phase:$phase,message:$message,updated_at:$at}' > "$QM_RUN/zerotier-startup.new" && mv "$QM_RUN/zerotier-startup.new" "$QM_RUN/zerotier-startup.json"
}
zt_install(){
    if zt_installed;then zt_start;return;fi
    zt_capable || return 1
    if [ -e "$zt_home" ] || [ -L "$zt_home" ];then zt_owned || return 1
    else
        mkdir -m 700 "$zt_home" && printf '1\n' > "$zt_home/$zt_marker" || return 1
    fi
    if [ ! -e "$zt_home/local.conf" ] && [ ! -L "$zt_home/local.conf" ];then
        [ ! -L "$zt_home/local.conf.new" ] || return 1
        printf '%s\n' '{"settings":{"primaryPort":39994,"allowSecondaryPort":false,"portMappingEnabled":false,"allowManagementFrom":["127.0.0.1/32"],"softwareUpdate":"disable","enableMetrics":false,"concurrency":1}}' > "$zt_home/local.conf.new" && chmod 600 "$zt_home/local.conf.new" && mv "$zt_home/local.conf.new" "$zt_home/local.conf" || return 1
    fi
    zt_local_valid || return 1
    zt_save false && zt_start
}
zt_start(){
    local command n=0
    zt_installed && zt_capable && zt_local_valid || return 1
    if ! zt_running;then
        [ -z "$(pidof zerotier-one 2>/dev/null)" ] || return 1
        command=$(jq -cn --arg bin "$zt_bin" --arg home "$zt_home" '[$bin,"-p39994",$home]')
        net_spawn qmi-zerotier "$command" || return 1
    fi
    until zt_rpc GET /status >/dev/null;do n=$((n+1));[ "$n" -lt 12 ] || return 1;sleep 1;done
    if ubus call service list '{"name":"qmi-zerotier-monitor"}' | jq -e '.["qmi-zerotier-monitor"].instances.worker.running==true' >/dev/null;then return 0;fi
    command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/zerotier-monitor.sh"]')
    net_spawn qmi-zerotier-monitor "$command"
}
zt_stop(){
    local pid daemon n=0
    pid=$(ubus call service list '{"name":"qmi-zerotier-monitor"}' | jq -r '.["qmi-zerotier-monitor"].instances.worker.pid//empty')
    ubus call service delete '{"name":"qmi-zerotier-monitor"}' >/dev/null 2>&1 || true
    case "$pid" in ''|*[!0-9]*) ;; *) while kill -0 "$pid" 2>/dev/null;do n=$((n+1));[ "$n" -lt 60 ] || return 1;sleep 0.1;done;;esac
    daemon=$(ubus call service list '{"name":"qmi-zerotier"}' | jq -r '.["qmi-zerotier"].instances.worker.pid//empty')
    ubus call service delete '{"name":"qmi-zerotier"}' >/dev/null 2>&1 || true
    n=0;case "$daemon" in ''|*[!0-9]*) ;; *) while kill -0 "$daemon" 2>/dev/null;do n=$((n+1));[ "$n" -lt 100 ] || return 1;sleep 0.1;done;;esac
    zt_clear_access
}
zt_chain(){
    local tool=$1 protocol=$2 iface port
    if "$tool" -S QMI_ZT_IN >/dev/null 2>&1;then
        "$tool" -C QMI_ZT_IN -m comment --comment "$zt_marker" -j RETURN 2>/dev/null || return 1
    else "$tool" -N QMI_ZT_IN || return 1;fi
    "$tool" -F QMI_ZT_IN || return 1
    "$tool" -A QMI_ZT_IN -p udp --dport "$zt_port" -j ACCEPT || return 1
    port=$(zt_web_port)
    for iface in $(printf '%s' "$zt_interfaces" | jq -r '.[]');do
        "$tool" -A QMI_ZT_IN -i "$iface" -p tcp --dport "$port" -j ACCEPT && "$tool" -A QMI_ZT_IN -i "$iface" -p "$protocol" -j ACCEPT || return 1
    done
    "$tool" -A QMI_ZT_IN -m comment --comment "$zt_marker" -j RETURN || return 1
    "$tool" -C INPUT -m comment --comment "$zt_marker" -j QMI_ZT_IN 2>/dev/null || "$tool" -I INPUT 1 -m comment --comment "$zt_marker" -j QMI_ZT_IN
}
zt_clear_access(){
    local tool before
    for tool in iptables ip6tables;do
        if "$tool" -S QMI_ZT_IN >/dev/null 2>&1;then
            "$tool" -C QMI_ZT_IN -m comment --comment "$zt_marker" -j RETURN 2>/dev/null || return 1
            "$tool" -D INPUT -m comment --comment "$zt_marker" -j QMI_ZT_IN 2>/dev/null || true
            "$tool" -F QMI_ZT_IN && "$tool" -X QMI_ZT_IN || return 1
        fi
    done
    if [ -s "$zt_access" ];then
        before=$(cat "$zt_access");rm -f "$zt_access"
        [ "$before" = '[]' ] || /bin/sh "$QM_ROOT/service.sh" bind
    fi
}
zt_refresh_access(){
    local networks interfaces iface family address addresses='[]' before
    networks=$(zt_rpc GET /network) || return 1
    interfaces=$(printf '%s' "$networks" | jq -ce '[.[]|select(.status=="OK")|.portDeviceName|select(type=="string" and startswith("zt") and length<=15)]|unique') || return 1
    for iface in $(printf '%s' "$interfaces" | jq -r '.[]');do
        case "$iface" in *[!a-z0-9]*) return 1;;esac
        while read -r family address;do
            case "$family:$address" in inet:*|inet6:*) ;; *) continue;;esac
            address=${address%/*};case "$address" in ''|*[!0-9a-fA-F:.]*) return 1;;esac
            addresses=$(printf '%s' "$addresses" | jq -c --arg interface "$iface" --arg address "$address" --arg family "$family" '.+[{interface:$interface,address:$address,family:$family}]')
        done <<EOF
$(ip -o addr show dev "$iface" scope global 2>/dev/null | awk '$3=="inet" || $3=="inet6" {print $3,$4}')
EOF
    done
    addresses=$(printf '%s' "$addresses" | jq -c 'unique_by([.family,.address])|sort_by(.family,.address)')
    before=$(cat "$zt_access" 2>/dev/null) || before=''
    if [ "$addresses" != "$before" ] || ! iptables -C INPUT -m comment --comment "$zt_marker" -j QMI_ZT_IN 2>/dev/null || ! ip6tables -C INPUT -m comment --comment "$zt_marker" -j QMI_ZT_IN 2>/dev/null;then
        zt_interfaces=$interfaces
        zt_chain iptables icmp && zt_chain ip6tables ipv6-icmp || return 1
        printf '%s\n' "$addresses" > "$zt_access.new" && mv "$zt_access.new" "$zt_access" || return 1
        # Installing/stopping without an assigned overlay address changes no
        # web listeners. Avoid restarting the server handling the control page.
        if [ "$addresses" != '[]' ] || { [ -n "$before" ] && [ "$before" != '[]' ]; };then
            /bin/sh "$QM_ROOT/service.sh" bind || return 1
        fi
    fi
}
zt_resume(){
    zt_boot_enabled || return 0
    ubus call service list '{"name":"qmi-zerotier-startup"}' 2>/dev/null | jq -e '.["qmi-zerotier-startup"].instances.worker.running==true' >/dev/null && return 0
    local command
    command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/zerotier-startup.sh"]')
    net_spawn qmi-zerotier-startup "$command"
}
