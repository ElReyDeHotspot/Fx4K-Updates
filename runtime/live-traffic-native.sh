#!/bin/sh
lt_cfg=$QM_ROOT/config/live-traffic.json
lt_stats=$QM_RUN/live-traffic.json
lt_blocks=$QM_ROOT/config/traffic-blocklist.json
lt_blockfile=/tmp/dnsmasq.d/qmanager-blocklist.conf
lt_marker=QMI-BLOCKLIST-1
lt_json(){ local value;if value=$(jq -cs 'if length==1 and (.[0]|type)=="object" then .[0] else {} end' "$1" 2>/dev/null) && [ -n "$value" ];then printf '%s\n' "$value";else echo '{}';fi; }
lt_capable(){ [ -x "$QM_ROOT/bin/live-traffic" ] && [ "$(sha256sum "$QM_ROOT/bin/live-traffic"|cut -d' ' -f1)" = "$(jq -r .sha256 "$QM_ROOT/live-traffic.json")" ] && [ -r /proc/net/nf_conntrack ] && [ "$(cat /proc/sys/net/netfilter/nf_conntrack_acct 2>/dev/null)" = 1 ] && command -v tcpdump >/dev/null && command -v conntrack >/dev/null; }
lt_running(){ ubus call service list '{"name":"qmi-live-traffic"}' | jq -e '.["qmi-live-traffic"].instances.collector.running==true' >/dev/null; }
lt_start(){
    lt_capable || return 1
    local spec
    spec=$(jq -cn --arg root "$QM_ROOT" --arg output "$lt_stats" '{name:"qmi-live-traffic",instances:{collector:{command:[$root+"/bin/live-traffic","-output",$output],env:{GOMEMLIMIT:"48MiB",GOMAXPROCS:"1"},respawn:["3600","5","3"],stdout:false,stderr:false}}}')
    ubus call service set "$spec" >/dev/null
}
lt_monitor_save(){ jq -n --argjson enabled "$1" '{schema:1,enabled:$enabled}' > "$lt_cfg.new" && chmod 600 "$lt_cfg.new" && mv "$lt_cfg.new" "$lt_cfg"; }
lt_status(){
    local capable=false running=false worker=false
    lt_capable && capable=true;lt_running && running=true
    ubus call service list '{"name":"qmi-blocklist"}' 2>/dev/null | jq -e '.["qmi-blocklist"].instances.worker.running==true' >/dev/null && worker=true
    printf '%s\n' "$(lt_json "$lt_stats")" | jq --argjson capable "$capable" --argjson running "$running" --argjson cfg "$(lt_json "$lt_cfg")" --argjson blocks "$(lt_json "$lt_blocks")" --argjson job "$(lt_json "$QM_RUN/blocklist-job.json")" --argjson worker "$worker" --argjson now "$(date +%s)" '($job.updated_at|if type=="number" then . else 0 end) as $at | (if ($job.phase=="starting" or $job.phase=="running") and $worker==false and ($now-$at>30 or $at>$now) then {phase:"failed",message:"The block-list request was interrupted. Retry the setting."} else $job end) as $job | {success:true,capable:$capable,running:$running,enabled:($cfg.enabled==true),stats:.,blocklist:{enabled:($blocks.enabled==true),domains:($blocks.domains//[]),devices:($blocks.devices//[])},job:$job,privacy:"RAM-only traffic metadata; no packet payloads or PCAP files stored.",scope:"WAN interface counters and observed Internet flows. DNS identification can be partial."}'
}
lt_block_validate(){
    # The router jq build has no regex engine. Validate ASCII and labels with
    # string/array operations instead of test().
    jq -ce '
      def domain: type=="string" and length<=253 and
        (explode|all(.==45 or .==46 or (.>=48 and .<=57) or (.>=97 and .<=122))) and
        (split(".")|length>=2 and all(.[];length>=1 and length<=63 and (startswith("-")|not) and (endswith("-")|not)));
      def mac: . as $mac | (split(":")|length==6 and all(.[];length==2 and (explode|all((.>=48 and .<=57) or (.>=97 and .<=102))))) and ("02468ace"|contains($mac[1:2])) and .!="00:00:00:00:00:00";
      select(type=="object" and (.enabled|type)=="boolean" and (.domains|type)=="array" and (.devices|type)=="array")|
      select((.domains|length)<=128 and (.devices|length)<=64)|
      .domains|=map(ascii_downcase|rtrimstr("."))|
      select(all(.domains[];domain))|
      .devices|=map({mac:(.mac|ascii_downcase),name:(.name//"Device")})|
      select(all(.devices[];(.name|type)=="string" and (.name|length)<=64 and (.mac|mac)))|
      {schema:1,enabled,domains:(.domains|unique),devices:(.devices|unique_by(.mac))}'
}

lt_chain_owned(){ "$1" -C "$2" -m comment --comment "$lt_marker" -j RETURN 2>/dev/null; }
lt_chain(){
    local tool=$1 config=$2 parent=QMI_BLOCK_FWD child active mac count
    if "$tool" -S "$parent" >/dev/null 2>&1;then lt_chain_owned "$tool" "$parent" || return 1
    else "$tool" -N "$parent" && "$tool" -A "$parent" -m comment --comment "$lt_marker" -j RETURN || return 1;fi
    active=$("$tool" -S "$parent"|sed -n 's/^-A QMI_BLOCK_FWD -j \(QMI_BLOCK_[AB]\)$/\1/p'|head -1)
    child=QMI_BLOCK_A;[ "$active" != "$child" ] || child=QMI_BLOCK_B
    if "$tool" -S "$child" >/dev/null 2>&1;then
        lt_chain_owned "$tool" "$child" || return 1
        count=$("$tool" -S "$child"|grep -c '^-A ')
        while [ "$count" -gt 1 ];do "$tool" -D "$child" 1 || return 1;count=$((count-1));done
    else "$tool" -N "$child" && "$tool" -A "$child" -m comment --comment "$lt_marker" -j RETURN || return 1;fi
    "$tool" -I "$child" 1 -o br-lan -j RETURN || return 1
    if printf '%s' "$config" | jq -e '.enabled==true' >/dev/null;then
        for mac in $(printf '%s' "$config" | jq -r '.devices[].mac');do
            [ "$mac" != "$(cat /sys/class/net/br-lan/address)" ] || return 1
            "$tool" -I "$child" 2 -i br-lan -m mac --mac-source "$mac" -j DROP || return 1
        done
    fi
    if [ -n "$active" ];then "$tool" -R "$parent" 1 -j "$child" || return 1
    else "$tool" -I "$parent" 1 -j "$child" || return 1;fi
    if printf '%s' "$config" | jq -e '.enabled==true and (.devices|length)>0' >/dev/null;then
        "$tool" -C FORWARD -m comment --comment "$lt_marker" -j "$parent" 2>/dev/null || "$tool" -I FORWARD 1 -m comment --comment "$lt_marker" -j "$parent" || return 1
    else while "$tool" -C FORWARD -m comment --comment "$lt_marker" -j "$parent" 2>/dev/null;do "$tool" -D FORWARD -m comment --comment "$lt_marker" -j "$parent" || return 1;done;fi
}
lt_dns_apply(){
    local config=$1 temp domain changed=false
    [ ! -L /tmp/dnsmasq.d ] && [ -d /tmp/dnsmasq.d ] && [ "$(stat -c %u /tmp/dnsmasq.d)" = 0 ] || return 1
    if [ -e "$lt_blockfile" ] || [ -L "$lt_blockfile" ];then [ ! -L "$lt_blockfile" ] && grep -qx "# $lt_marker" "$lt_blockfile" || return 1;fi
    temp=$(mktemp "$QM_RUN/block-dns.XXXXXX") || return 1
    printf '# %s\n' "$lt_marker" > "$temp"
    if printf '%s' "$config" | jq -e '.enabled==true' >/dev/null;then
        for domain in $(printf '%s' "$config" | jq -r '.domains[]');do printf 'address=/%s/0.0.0.0\naddress=/%s/::\nlocal=/%s/\n' "$domain" "$domain" "$domain" >> "$temp";done
    fi
    if ! cmp -s "$temp" "$lt_blockfile";then
        cp "$temp" "$lt_blockfile.new" && chmod 644 "$lt_blockfile.new" && chcon --reference=/var/etc/dnsmasq.conf.lan_dns "$lt_blockfile.new" && mv "$lt_blockfile.new" "$lt_blockfile" || { rm -f "$temp";return 1; }
        dnsmasq --test -C /var/etc/dnsmasq.conf.lan_dns >/dev/null 2>&1 && /etc/init.d/dnsmasq restart >/dev/null 2>&1 || { rm -f "$temp";return 1; }
    fi
    rm -f "$temp"
}
lt_block_apply(){
    local digest recorded tool ready=true need=false
    digest=$(printf '%s' "$1"|sha256sum|cut -d' ' -f1)
    recorded=$(cat "$QM_RUN/blocklist-applied" 2>/dev/null) || recorded=''
    printf '%s' "$1" | jq -e '.enabled==true and (.devices|length)>0' >/dev/null && need=true
    for tool in iptables ip6tables;do
        if [ "$need" = true ];then "$tool" -C FORWARD -m comment --comment "$lt_marker" -j QMI_BLOCK_FWD 2>/dev/null && lt_chain_owned "$tool" QMI_BLOCK_FWD || ready=false
        else "$tool" -C FORWARD -m comment --comment "$lt_marker" -j QMI_BLOCK_FWD 2>/dev/null && ready=false;fi
    done
    if [ "$ready" = true ] && [ "$recorded" = "$digest $(sha256sum "$lt_blockfile" 2>/dev/null|cut -d' ' -f1)" ];then return 0;fi
    rm -f "$QM_RUN/blocklist-applied"
    lt_dns_apply "$1" && lt_chain iptables "$1" && lt_chain ip6tables "$1" || return 1
    printf '%s %s\n' "$digest" "$(sha256sum "$lt_blockfile"|cut -d' ' -f1)" > "$QM_RUN/blocklist-applied"
}
lt_block_resume(){
    local config
    [ -s "$lt_blocks" ] || return 0
    config=$(lt_json "$lt_blocks" | lt_block_validate) || return 1
    printf '%s' "$config" | jq -e '.schema==1' >/dev/null || return 0
    lt_block_apply "$config"
}
lt_block_monitor(){
    local spec
    ubus call service delete '{"name":"qmi-blocklist-monitor"}' >/dev/null 2>&1 || true
    jq -e '.enabled==true' "$lt_blocks" >/dev/null 2>&1 || return 0
    spec=$(jq -cn --arg root "$QM_ROOT" '{name:"qmi-blocklist-monitor",instances:{worker:{command:["/bin/sh",$root+"/blocklist-monitor.sh"],respawn:["3600","5","3"],stdout:false,stderr:false}}}')
    ubus call service set "$spec" >/dev/null
}
