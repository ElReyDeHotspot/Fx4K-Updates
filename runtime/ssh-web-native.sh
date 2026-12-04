#!/bin/sh
sshgw_port=222
sshgw_chain=QMI_SSHWEB_IN
sshgw_marker=QMI-INSEEGO-SSH-WEB-1
sshgw_capable(){
    [ -x "$QM_ROOT/bin/ssh-web" ] && [ ! -L "$QM_ROOT/bin/ssh-web" ] &&
      [ "$(sha256sum "$QM_ROOT/bin/ssh-web" | cut -d' ' -f1)" = "$(jq -r .sha256 "$QM_ROOT/ssh-web.json")" ]
}
sshgw_ssh_port(){
    local port
    port=$(uci -q get 'dropbear.@dropbear[0].Port') || port=22
    case "$port" in ''|*[!0-9]*) port=22;;esac
    [ "$port" -gt 0 ] && [ "$port" -le 65535 ] || port=22
    printf '%s' "$port"
}
sshgw_rules_one(){
    local tool=$1 iface count last
    if "$tool" -S "$sshgw_chain" >/dev/null 2>&1;then
        "$tool" -C "$sshgw_chain" -m comment --comment "$sshgw_marker" -j RETURN 2>/dev/null || return 1
    else
        "$tool" -N "$sshgw_chain" || return 1
        "$tool" -A "$sshgw_chain" -m comment --comment "$sshgw_marker" -j RETURN || { "$tool" -X "$sshgw_chain";return 1; }
    fi
    last=$("$tool" -S "$sshgw_chain" | tail -n 1)
    [ "$last" = "-A $sshgw_chain -m comment --comment $sshgw_marker -j RETURN" ] || return 1
    # Keep the ownership sentinel while replacing the rules before it.
    count=$("$tool" -S "$sshgw_chain" | grep -c '^-A ')
    while [ "$count" -gt 1 ];do "$tool" -D "$sshgw_chain" 1 || return 1;count=$((count-1));done
    for iface in $(printf '%s' "$sshgw_ifaces" | jq -r '.[]');do
        case "$iface" in ''|*[!A-Za-z0-9_.-]*) return 1;;esac
        "$tool" -I "$sshgw_chain" 1 -i "$iface" -p tcp --dport "$sshgw_port" -j ACCEPT || return 1
    done
    "$tool" -C INPUT -m comment --comment "$sshgw_marker" -j "$sshgw_chain" 2>/dev/null ||
      "$tool" -I INPUT 1 -m comment --comment "$sshgw_marker" -j "$sshgw_chain"
}
sshgw_rules(){
    local before
    sshgw_ifaces=$(printf '%s' "$1" | jq -ce 'unique|sort') || return 1
    before=$(cat "$QM_RUN/ssh-web-firewall.json" 2>/dev/null) || before=''
    if [ "$before" = "$sshgw_ifaces" ] && iptables -C INPUT -m comment --comment "$sshgw_marker" -j "$sshgw_chain" 2>/dev/null && ip6tables -C INPUT -m comment --comment "$sshgw_marker" -j "$sshgw_chain" 2>/dev/null && iptables -C "$sshgw_chain" -m comment --comment "$sshgw_marker" -j RETURN 2>/dev/null && ip6tables -C "$sshgw_chain" -m comment --comment "$sshgw_marker" -j RETURN 2>/dev/null;then return 0;fi
    sshgw_rules_one iptables && sshgw_rules_one ip6tables || return 1
    printf '%s\n' "$sshgw_ifaces" > "$QM_RUN/ssh-web-firewall.json.new" && mv "$QM_RUN/ssh-web-firewall.json.new" "$QM_RUN/ssh-web-firewall.json"
}
sshgw_status(){
    local running=false enabled=false host port
    host=$(ip -o -4 addr show br-lan 2>/dev/null | awk '{print $4;exit}' | cut -d/ -f1)
    port=$(sshgw_ssh_port)
    if ubus call service list '{"name":"qmanager-inseego"}' | jq -e '.["qmanager-inseego"].instances.sshweb.running==true' >/dev/null;then
        [ "$(curl -q --noproxy '*' -fsS --connect-timeout 1 --max-time 2 "http://127.0.0.1:$sshgw_port/health" 2>/dev/null)" = QMI-SSH-WEB-1 ] && running=true
    fi
    { pidof dropbear >/dev/null 2>&1 || pidof sshd >/dev/null 2>&1; } && enabled=true
    jq -n --arg host "$host" --argjson port "$port" --argjson running "$running" --argjson enabled "$enabled" --argjson gateway "$sshgw_port" \
      '{success:true,gateway_running:$running,gateway_port:$gateway,ssh_enabled:$enabled,host:$host,ssh_port:$port,user:"root"}'
}
