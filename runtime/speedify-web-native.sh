#!/bin/sh
spweb_port=224
spweb_chain=QMI_SPEEDIFYWEB_IN
spweb_marker=QMI-SPEEDIFY-WEB-1
spweb_capable(){
    [ -x "$QM_ROOT/bin/speedify-web" ] && [ ! -L "$QM_ROOT/bin/speedify-web" ] &&
      [ "$(sha256sum "$QM_ROOT/bin/speedify-web" | cut -d' ' -f1)" = "$(jq -r .sha256 "$QM_ROOT/speedify-web.json")" ]
}
spweb_rules_one(){
    local tool=$1 iface count last
    if "$tool" -S "$spweb_chain" >/dev/null 2>&1;then
        "$tool" -C "$spweb_chain" -m comment --comment "$spweb_marker" -j RETURN 2>/dev/null || return 1
    else
        "$tool" -N "$spweb_chain" || return 1
        "$tool" -A "$spweb_chain" -m comment --comment "$spweb_marker" -j RETURN || { "$tool" -X "$spweb_chain";return 1; }
    fi
    last=$("$tool" -S "$spweb_chain" | tail -n 1)
    [ "$last" = "-A $spweb_chain -m comment --comment $spweb_marker -j RETURN" ] || return 1
    # Keep the ownership sentinel while replacing the rules before it.
    count=$("$tool" -S "$spweb_chain" | grep -c '^-A ')
    while [ "$count" -gt 1 ];do "$tool" -D "$spweb_chain" 1 || return 1;count=$((count-1));done
    for iface in $(printf '%s' "$spweb_ifaces" | jq -r '.[]');do
        case "$iface" in ''|*[!A-Za-z0-9_.-]*) return 1;;esac
        "$tool" -I "$spweb_chain" 1 -i "$iface" -p tcp --dport "$spweb_port" -j ACCEPT || return 1
    done
    "$tool" -C INPUT -m comment --comment "$spweb_marker" -j "$spweb_chain" 2>/dev/null ||
      "$tool" -I INPUT 1 -m comment --comment "$spweb_marker" -j "$spweb_chain"
}
spweb_rules(){
    local before
    spweb_ifaces=$(printf '%s' "$1" | jq -ce 'unique|sort') || return 1
    before=$(cat "$QM_RUN/speedify-web-firewall.json" 2>/dev/null) || before=''
    if [ "$before" = "$spweb_ifaces" ] && iptables -C INPUT -m comment --comment "$spweb_marker" -j "$spweb_chain" 2>/dev/null && ip6tables -C INPUT -m comment --comment "$spweb_marker" -j "$spweb_chain" 2>/dev/null && iptables -C "$spweb_chain" -m comment --comment "$spweb_marker" -j RETURN 2>/dev/null && ip6tables -C "$spweb_chain" -m comment --comment "$spweb_marker" -j RETURN 2>/dev/null;then return 0;fi
    spweb_rules_one iptables && spweb_rules_one ip6tables || return 1
    printf '%s\n' "$spweb_ifaces" > "$QM_RUN/speedify-web-firewall.json.new" && mv "$QM_RUN/speedify-web-firewall.json.new" "$QM_RUN/speedify-web-firewall.json"
}
spweb_bind(){
    local lan tail zero command spec
    spweb_capable && sp_gui_installed || return 1
    lan=$(ip -o -4 addr show br-lan | awk '{print $4;exit}' | cut -d/ -f1)
    tail=$(ip -o -4 addr show qmi-ts0 2>/dev/null | awk '{print $4;exit}' | cut -d/ -f1)
    case "$lan$tail" in ''|*[!0-9.]*) return 1;;esac
    zero=$(jq -ce 'select(type=="array")|unique_by([.family,.address])' "$QM_RUN/zerotier-access.json" 2>/dev/null) || zero='[]'
    spweb_ifaces=$(jq -cn --arg tail "$tail" --argjson zero "$zero" '["br-lan"]+(if $tail!="" then ["qmi-ts0"] else [] end)+[$zero[].interface|select(type=="string")]|unique')
    spweb_rules "$spweb_ifaces" || return 1
    command=$(jq -cn --arg bin "$QM_ROOT/bin/speedify-web" --arg assets "$sp_base/$(jq -r .version "$sp_meta")/usr/share/luci-app-speedify/docroot" --arg lan "$lan" --arg tail "$tail" --argjson zero "$zero" '[$bin,"-assets",$assets,"-listen","127.0.0.1:224","-listen",($lan+":224")]+(if $tail!="" then ["-listen",($tail+":224")] else [] end)+[$zero[]|"-listen",((if .family=="inet6" then "["+.address+"]" else .address end)+":224")]') || return 1
    spec=$(jq -cn --argjson command "$command" '{name:"qmi-speedify-web",instances:{web:{command:$command,env:{GOMEMLIMIT:"32MiB",GOMAXPROCS:"1"},respawn:["3600","5","3"],stdout:false,stderr:false}}}')
    ubus call service set "$spec" >/dev/null
}
