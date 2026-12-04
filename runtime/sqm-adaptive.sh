#!/bin/sh
sqm_effective_config(){
    local cfg=${1:-} dev
    [ -n "$cfg" ] || cfg=$(sqm_read_config) || return 1
    if printf '%s' "$cfg" | jq -e '.mode=="adaptive" and .adaptive.follow_cellular==true' >/dev/null;then
        dev=$(ip -j -4 route show table all | jq -r '[.[]|select(.dst=="default" and (.dev//""|startswith("rmnet_data")))]|sort_by(.metric//0)|.[0].dev//empty')
        if [ -n "$dev" ] && ! ip -j link show dev "$dev" | jq -e '.[0].flags|index("UP")!=null' >/dev/null;then dev='';fi
        if [ -z "$dev" ];then dev=$(ip -j address show | jq -r '[.[]|select((.ifname|startswith("rmnet_data")) and (.flags|index("UP")!=null) and (.addr_info|any(.scope=="global")))]|.[0].ifname//empty');fi
        if [ -n "$dev" ];then sqm_device_valid "$dev" || return 1;printf '%s' "$cfg" | jq --arg dev "$dev" '.device=$dev';return;fi
    fi
    printf '%s\n' "$cfg"
}
sqm_adaptive_valid(){
    jq -e '.adaptive as $a|($a|type)=="object" and
      ([$a.min_upload_kbps,$a.base_upload_kbps,$a.max_upload_kbps,$a.min_download_kbps,$a.base_download_kbps,$a.max_download_kbps]|all(type=="number" and .==floor and .>=100 and .<=2500000)) and
      $a.min_upload_kbps<=$a.base_upload_kbps and $a.base_upload_kbps<=$a.max_upload_kbps and
      $a.min_download_kbps<=$a.base_download_kbps and $a.base_download_kbps<=$a.max_download_kbps and
       (($a.follow_cellular//false)|type)=="boolean" and (if $a.follow_cellular==true then (.device|startswith("rmnet_data")) else true end) and ($a.target_ms|type)=="number" and $a.target_ms>=5 and $a.target_ms<=25 and $a.target_ms==($a.target_ms|floor) and
      .upload_kbps==$a.base_upload_kbps and .download_kbps==$a.base_download_kbps' "$1" >/dev/null
}
sqm_adaptive_suggestions(){
    local saved cfg
    cfg=$(sqm_read_config) || return 1
    saved=$(cat "$QM_ROOT/state/sqm-smart-result.json" 2>/dev/null) || saved=null
    jq -n --argjson cfg "$cfg" --argjson saved "$saved" '
      (if $saved.config.device==$cfg.device and $saved.baseline.download.mbps>0 and $saved.baseline.upload.mbps>0
       then {up:($saved.baseline.upload.mbps*1000),down:($saved.baseline.download.mbps*1000),source:"Last measured unshaped capacity"}
       else {up:$cfg.upload_kbps,down:$cfg.download_kbps,source:"Saved rates; set bounds from your known connection speeds"} end) as $cap |
      def rate($x):[2500000,([100,($x/100|floor)*100]|max)]|min;
      {source:$cap.source,settings:{min_upload_kbps:rate($cap.up*0.15),base_upload_kbps:rate($cap.up*0.85),max_upload_kbps:rate($cap.up*1.1),
        min_download_kbps:rate($cap.down*0.2),base_download_kbps:rate($cap.down*0.85),max_download_kbps:rate($cap.down*1.1),target_ms:10,follow_cellular:($cfg.device|startswith("rmnet_data"))}}'
}
sqm_adaptive_probe(){
    local dev=$1 n=$2 host=$3 file=$QM_RUN/sqm-probe-$2
    ping -4 -n -I "$dev" -c 1 -W 1 "$host" 2>/dev/null |
      awk '/time[=<]/{split($0,a,/time[=<]/);split(a[2],b," ");if(b[1]+0>0&&b[1]+0<10000){print b[1]+0;found=1;exit}}END{if(!found)print "null"}' > "$file"
}
sqm_adaptive_poll(){
    local dev=$1 p1 p2
    sqm_adaptive_probe "$dev" 1 1.1.1.1 & p1=$!
    sqm_adaptive_probe "$dev" 2 8.8.8.8 & p2=$!
    wait "$p1" 2>/dev/null || true;wait "$p2" 2>/dev/null || true
}
sqm_adaptive_rates(){
    local up=$1 down=$2
    sqm_ifb_owned "$sqm_up" && sqm_ifb_owned "$sqm_down" || return 1
    tc class change dev "$sqm_up" parent 3a00: classid 3a00:10 htb rate "${up}kbit" ceil "${up}kbit" burst 32k cburst 32k quantum 1514 &&
      tc class change dev "$sqm_down" parent 3a00: classid 3a00:10 htb rate "${down}kbit" ceil "${down}kbit" burst 32k cburst 32k quantum 1514
}
sqm_adaptive_tick(){
    local cfg=$1 dev previous rtt1 rtt2 rx tx index now qup qdown next old_up old_down
    dev=$(printf '%s' "$cfg" | jq -r .device)
    previous=$(cat "$QM_RUN/sqm-adaptive.json" 2>/dev/null) || previous=null
    rtt1=$(cat "$QM_RUN/sqm-probe-1" 2>/dev/null) || rtt1=null
    rtt2=$(cat "$QM_RUN/sqm-probe-2" 2>/dev/null) || rtt2=null
    rx=$(cat "/sys/class/net/$dev/statistics/rx_bytes") && tx=$(cat "/sys/class/net/$dev/statistics/tx_bytes") && index=$(cat "/sys/class/net/$dev/ifindex") || return 1
    now=$(cut -d. -f1 /proc/uptime)
    qup=$(tc -s -j qdisc show dev "$sqm_up" | jq -er '.[]|select(.kind=="fq_codel")|.bytes') || return 1
    qdown=$(tc -s -j qdisc show dev "$sqm_down" | jq -er '.[]|select(.kind=="fq_codel")|.bytes') || return 1
    next=$(jq -n --argjson cfg "$cfg" --argjson previous "$previous" --argjson now "$now" --argjson ifindex "$index" --argjson rx "$rx" --argjson tx "$tx" --argjson qup "$qup" --argjson qdown "$qdown" --argjson rtt1 "$rtt1" --argjson rtt2 "$rtt2" \
      '{cfg:$cfg,previous:$previous,now:$now,ifindex:$ifindex,rx:$rx,tx:$tx,qup:$qup,qdown:$qdown,rtt:[$rtt1,$rtt2]}|.' | jq -f "${QMI_SQM_ADAPT_LIB:-$QM_ROOT}/sqm-adaptive-policy.jq") || return 1
    old_up=$(printf '%s' "$previous" | jq -r '.upload_kbps//0');old_down=$(printf '%s' "$previous" | jq -r '.download_kbps//0')
    if [ "$old_up" != "$(printf '%s' "$next" | jq -r .upload_kbps)" ] || [ "$old_down" != "$(printf '%s' "$next" | jq -r .download_kbps)" ];then
        if ! sqm_adaptive_rates "$(printf '%s' "$next" | jq -r .upload_kbps)" "$(printf '%s' "$next" | jq -r .download_kbps)";then
            sqm_adaptive_rates "$(printf '%s' "$cfg" | jq -r .upload_kbps)" "$(printf '%s' "$cfg" | jq -r .download_kbps)" || true
            printf '%s\n' '{"status":"error","message":"A rate change failed; attempting the configured baseline. Live limits are unverified."}' > "$QM_RUN/sqm-adaptive.new" && mv "$QM_RUN/sqm-adaptive.new" "$QM_RUN/sqm-adaptive.json"
            return 1
        fi
    fi
    printf '%s\n' "$next" > "$QM_RUN/sqm-adaptive.new" && mv "$QM_RUN/sqm-adaptive.new" "$QM_RUN/sqm-adaptive.json"
}

sqm_adaptive_start_worker(){
    local spec
    spec=$(jq -cn --arg script "$QM_ROOT/sqm-worker.sh" '{name:"qmi-sqm",instances:{worker:{command:["/bin/sh",$script],respawn:["3600","5","3"],stdout:false,stderr:false}}}') || return 1
    ubus call service delete '{"name":"qmi-sqm"}' >/dev/null 2>&1 || true
    ubus call service set "$spec" >/dev/null
}
