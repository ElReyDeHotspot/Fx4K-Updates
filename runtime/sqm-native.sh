#!/bin/sh
# QMI-SQM-1: owned IFB queues; retain native WAN root qdiscs and packet marks.
sqm_config=$QM_ROOT/config/sqm.json
sqm_owned=$QM_RUN/sqm-owned.json
sqm_marker=QMI-SQM-1
sqm_up=qmsqup
sqm_down=qmsqdown
sqm_devices(){ ip -j link show | jq '[.[]|select(.ifname|startswith("rmnet_data") or .=="qmwan0")|{name:.ifname,up:(.flags|index("UP")!=null)}]'; }
sqm_device_valid(){ case "$1" in rmnet_data[0-9]|rmnet_data[0-9][0-9]|qmwan0) return 0;; *) return 1;;esac; }
sqm_valid_config(){
    jq -e '.schema==1 and (.enabled|type)=="boolean" and (.boot|type)=="boolean" and
      (.device|type)=="string" and (.device|explode|all(.==95 or (.>=48 and .<=57) or (.>=97 and .<=122))) and
      ([.upload_kbps,.download_kbps]|all(type=="number" and .==floor and .>=100 and .<=2500000))' "$1" >/dev/null && sqm_device_valid "$(jq -r .device "$1")" && { [ "$(jq -r '.mode//"manual"' "$1")" != adaptive ] || sqm_adaptive_valid "$1"; }
}
sqm_read_config(){
    if [ -e "$sqm_config" ];then sqm_valid_config "$sqm_config" && cat "$sqm_config"
    else printf '%s\n' '{"schema":1,"enabled":false,"boot":false,"device":"rmnet_data1","upload_kbps":10000,"download_kbps":50000}';fi
}
sqm_capable(){
    local c
    for c in tc ip jq flock;do command -v "$c" >/dev/null || return 1;done
    [ -r /proc/config.gz ] && zcat /proc/config.gz | grep -q '^CONFIG_NET_SCH_FQ_CODEL=y$' &&
      zcat /proc/config.gz | grep -q '^CONFIG_NET_SCH_HTB=y$' && zcat /proc/config.gz | grep -q '^CONFIG_IFB=y$'
}
sqm_owner(){ [ ! -L "$sqm_owned" ] && jq -e --arg marker "$sqm_marker" '.marker==$marker and (.device|type)=="string" and (.device|explode|all(.==95 or (.>=48 and .<=57) or (.>=97 and .<=122))) and (.ifindex|type)=="number"' "$sqm_owned" >/dev/null 2>&1 && sqm_device_valid "$(jq -r .device "$sqm_owned")"; }
sqm_ifb_owned(){ ip -d -j link show dev "$1" 2>/dev/null | jq -e --arg marker "$sqm_marker" '.[0].ifalias==$marker and .[0].linkinfo.info_kind=="ifb"' >/dev/null; }
sqm_filters(){ tc -j filter show dev "$1" "$2"; }
sqm_filter_ours(){
    # Exactly one matchall filter at our preference, redirecting to our IFB.
    sqm_filters "$1" "$2" | jq -e --arg target "$3" '[.[]|select(.pref==49150 and .options!=null)]|length==1 and .[0].pref==49150 and .[0].kind=="matchall" and
      (.[0].options.actions|length)==1 and .[0].options.actions[0].kind=="mirred" and .[0].options.actions[0].to_dev==$target' >/dev/null
}
sqm_ready(){
    local dev index pair side target
    sqm_owner || return 1
    dev=$(jq -r .device "$sqm_owned");index=$(ip -j link show dev "$dev" 2>/dev/null | jq -er '.[0].ifindex') || return 1
    [ "$index" = "$(jq -r .ifindex "$sqm_owned")" ] || return 1
    sqm_ifb_owned "$sqm_up" && sqm_ifb_owned "$sqm_down" || return 1
    sqm_filter_ours "$dev" egress "$sqm_up" && sqm_filter_ours "$dev" ingress "$sqm_down" || return 1
    for target in "$sqm_up" "$sqm_down";do
        tc -j qdisc show dev "$target" | jq -e 'any(.[];.kind=="htb" and .handle=="3a00:") and any(.[];.kind=="fq_codel" and .handle=="3a10:")' >/dev/null || return 1
    done
}
sqm_stop(){
    local dev index side target filters
    if ! [ -e "$sqm_owned" ];then
        # Unknown interfaces are never adopted or deleted.
        ip link show "$sqm_up" >/dev/null 2>&1 && return 1
        ip link show "$sqm_down" >/dev/null 2>&1 && return 1
        return 0
    fi
    sqm_owner || return 1
    dev=$(jq -r .device "$sqm_owned");index=$(ip -j link show dev "$dev" 2>/dev/null | jq -er '.[0].ifindex') || index=''
    if [ "$index" = "$(jq -r .ifindex "$sqm_owned")" ];then
        # Refuse to remove a replaced filter occupying our preference.
        for side in ingress egress;do
            target=$sqm_down;[ "$side" != egress ] || target=$sqm_up
            filters=$(sqm_filters "$dev" "$side") || return 1
            if printf '%s' "$filters" | jq -e 'any(.[];.pref==49150)' >/dev/null;then
                sqm_filter_ours "$dev" "$side" "$target" || return 1
            fi
        done
        for side in ingress egress;do
            if sqm_filters "$dev" "$side" | jq -e 'any(.[];.pref==49150)' >/dev/null;then
                tc filter del dev "$dev" "$side" pref 49150 || return 1
            fi
        done
        # Other services may have added filters since activation. Retain those.
        if [ "$(sqm_filters "$dev" ingress | jq length)" = 0 ] && [ "$(sqm_filters "$dev" egress | jq length)" = 0 ];then
            if tc -j qdisc show dev "$dev" | jq -e 'any(.[];.kind=="clsact")' >/dev/null;then tc qdisc del dev "$dev" clsact || return 1;fi
        fi
    fi
    for target in "$sqm_up" "$sqm_down";do
        if ip link show "$target" >/dev/null 2>&1;then sqm_ifb_owned "$target" && ip link del dev "$target" || return 1;fi
    done
    rm -f "$sqm_owned"
}
sqm_queue(){
    local target=$1 rate=$2
    ip link add "$target" type ifb && ip link set dev "$target" alias "$sqm_marker" && ip link set dev "$target" up &&
      tc qdisc add dev "$target" root handle 3a00: htb default 10 &&
      tc class add dev "$target" parent 3a00: classid 3a00:10 htb rate "${rate}kbit" ceil "${rate}kbit" burst 32k cburst 32k quantum 1514 &&
      tc qdisc add dev "$target" parent 3a00:10 handle 3a10: fq_codel target 5ms interval 100ms limit 1024 memory_limit 8mb ecn
}
sqm_attach(){
    local dev=$1 upload=$2 download=$3 index
    case "$dev" in rmnet_data[0-9]|rmnet_data[0-9][0-9]|qmwan0) ;; *) return 1;;esac
    ip link show "$sqm_up" >/dev/null 2>&1 && return 1
    ip link show "$sqm_down" >/dev/null 2>&1 && return 1
    ip -j link show dev "$dev" | jq -e '.[0].flags|index("UP")!=null' >/dev/null || return 1
    # Never take over an existing ingress/clsact hook (including Zapret hooks).
    tc -j qdisc show dev "$dev" | jq -e 'all(.[];.kind!="ingress" and .kind!="clsact")' >/dev/null || return 1
    index=$(ip -j link show dev "$dev" | jq -er '.[0].ifindex') || return 1
    jq -n --arg marker "$sqm_marker" --arg dev "$dev" --argjson index "$index" '{marker:$marker,device:$dev,ifindex:$index}' > "$sqm_owned.new" && mv "$sqm_owned.new" "$sqm_owned" || return 1
    if sqm_queue "$sqm_up" "$upload" && sqm_queue "$sqm_down" "$download" &&
      tc qdisc add dev "$dev" clsact &&
      tc filter add dev "$dev" ingress protocol all pref 49150 handle 1 matchall skip_hw action mirred egress redirect dev "$sqm_down" &&
      tc filter add dev "$dev" egress protocol all pref 49150 handle 1 matchall skip_hw action mirred egress redirect dev "$sqm_up" && sqm_ready;then return 0;fi
    sqm_stop || true
    return 1
}
sqm_reconcile(){
    local cfg dev upload download
    cfg=${1:-};[ -n "$cfg" ] || cfg=$(sqm_read_config) || return 1
    printf '%s' "$cfg" | jq -e '.enabled==true' >/dev/null || return 0
    if sqm_ready && [ "$(jq -r .device "$sqm_owned")" = "$(printf '%s' "$cfg" | jq -r .device)" ];then return 0;fi
    sqm_stop || return 1
    dev=$(printf '%s' "$cfg" | jq -r .device);upload=$(printf '%s' "$cfg" | jq -r .upload_kbps);download=$(printf '%s' "$cfg" | jq -r .download_kbps)
    sqm_attach "$dev" "$upload" "$download"
}
sqm_status(){
    local cfg devices ready=false supported=false up='[]' down='[]' status=off note='' test=null before=null after=null smart=null adaptive=null suggestions=null
    cfg=$(sqm_read_config) || { cgi_error sqm_config 'Saved SQM settings are invalid.';return; }
    devices=$(sqm_devices) || devices='[]'
    sqm_capable && supported=true
    if printf '%s' "$cfg" | jq -e .enabled >/dev/null;then
        status=waiting
        note='Queues are not active. The selected WAN may be down, or another service owns its traffic-control hooks.'
        if sqm_ready;then ready=true;status=active;note='Queues installed. Counters show traffic reaching SQM; they do not prove that every accelerated client flow is shaped.';fi
    fi
    if sqm_ifb_owned "$sqm_up";then up=$(tc -s -j qdisc show dev "$sqm_up") || up='[]';fi
    if sqm_ifb_owned "$sqm_down";then down=$(tc -s -j qdisc show dev "$sqm_down") || down='[]';fi
    test=$(cat "$QM_RUN/sqm-test.json" 2>/dev/null) || test=null
    before=$(cat "$QM_RUN/sqm-test-before.json" 2>/dev/null) || before=null
    after=$(cat "$QM_RUN/sqm-test-after.json" 2>/dev/null) || after=null
    smart=$(cat "$QM_RUN/sqm-smart.json" 2>/dev/null) || smart=$(cat "$QM_ROOT/state/sqm-smart-result.json" 2>/dev/null) || smart=null adaptive=null suggestions=null
    if [ -f "$QM_ROOT/sqm-adaptive.sh" ];then
        adaptive=$(cat "$QM_RUN/sqm-adaptive.json" 2>/dev/null) || adaptive=null
        adaptive=$(printf '%s' "$adaptive" | jq --argjson now "$(cut -d. -f1 /proc/uptime)" 'if type=="object" and .now!=null then .+{age_seconds:($now-.now)}|if .age_seconds>15 then .status="stale"|.message="Controller feedback is stale; inspect the service before relying on automatic limits." else . end else . end') || adaptive=null
        suggestions=$(sqm_adaptive_suggestions) || suggestions=null
    fi
    jq -n --argjson adaptive "$adaptive" --argjson suggestions "$suggestions" --argjson smart "$smart" --argjson test "$test" --argjson before "$before" --argjson after "$after" --argjson config "$cfg" --argjson devices "$devices" --argjson ready "$ready" --argjson supported "$supported" --arg status "$status" --arg note "$note" --argjson up "$up" --argjson down "$down" \
      '{success:true,adaptive:$adaptive,adaptive_suggestions:$suggestions,smart:$smart,bufferbloat:$test,comparison:{before:$before,after:$after},config:$config,devices:$devices,supported:$supported,active:$ready,status:$status,note:$note,upload:$up,download:$down,cake_available:false,ipa:"Qualcomm IPA is present. Hardware-accelerated traffic may bypass software queues; validate client throughput before relying on SQM."}'
}

if [ -f "$QM_ROOT/sqm-adaptive.sh" ];then . "$QM_ROOT/sqm-adaptive.sh";fi
