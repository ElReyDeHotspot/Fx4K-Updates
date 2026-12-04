#!/bin/sh
# Bounded router-originated cellular/Wi-Fi WAN test; never changes SQM settings.
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/sqm-native.sh"
umask 077
state=$QM_RUN/sqm-test.json
scratch=$QM_RUN/sqm-test-data
ping_pid='';load_pid='';watch_pid='';finished=false
write_state(){ jq -n --arg status "$1" --arg phase "$2" --arg message "$3" --argjson at "$(date +%s)" '{status:$status,phase:$phase,message:$message,updated_at:$at}' > "$state.new" && mv "$state.new" "$state"; }
cleanup(){
    [ -z "$ping_pid" ] || { kill "$ping_pid" 2>/dev/null || true;wait "$ping_pid" 2>/dev/null || true; }
    [ -z "$load_pid" ] || { kill "$load_pid" 2>/dev/null || true;wait "$load_pid" 2>/dev/null || true; }
    [ -z "$watch_pid" ] || { kill "$watch_pid" 2>/dev/null || true;wait "$watch_pid" 2>/dev/null || true; }
    [ "$finished" = true ] || write_state error interrupted 'Test did not finish. No grade is available.'
}
trap cleanup EXIT
trap 'exit 1' INT TERM
fail(){ finished=true;write_state error failed "$1";exit 1; }
exec 9>"$QM_RUN/sqm-test.lock";flock -n 9 || exit 1
test_lock(){ local fd=$1 n=0;until flock -n "$fd";do n=$((n+1));[ "$n" -lt 30 ] || return 1;sleep 0.1;done; }
if [ "${QMI_SQM_INTERNAL:-}" != smart ];then
    exec 8>"$QM_RUN/deploy.lock";test_lock 8 || fail 'A QManager update is running.'
    exec 7>"$QM_RUN/network-write.lock";test_lock 7 || fail 'A network or SIM operation is running.'
fi
dev=$(jq -er '.device|select(type=="string")' "$QM_RUN/sqm-test-request.json") || fail 'Missing test interface.'
sqm_device_valid "$dev" || fail 'Invalid test interface.'
ip -j link show dev "$dev" | jq -e '.[0].flags|index("UP")!=null' >/dev/null || fail 'The selected WAN is down.'
for c in iperf3 ping;do command -v "$c" >/dev/null || fail 'The router is missing a required test tool.';done
mkdir -p "$scratch" || fail 'Could not create the test workspace.'
config=$(sqm_read_config) || fail 'Saved SQM settings are invalid.'
if [ "${QMI_SQM_INTERNAL:-}" = smart ];then
    sqm_valid_config "$QMI_SQM_CONFIG_FILE" || fail 'Invalid internal trial configuration.'
    config=$(cat "$QMI_SQM_CONFIG_FILE")
fi
active=false
if sqm_ready && [ "$(jq -r .device "$sqm_owned")" = "$dev" ];then active=true;fi
started=$(date +%s)
summarize_ping(){
    local sent
    sent=$(awk '/packets transmitted/{print $1;exit}' "$1")
    case "$sent" in ''|*[!0-9]*) return 1;;esac
    awk '/time[=<]/{split($0,a,/time[=<]/);split(a[2],b," ");if(b[1]+0>0)print b[1]+0}' "$1" | jq -s --argjson sent "$sent" 'sort as $x|if length<15 then error("Insufficient ping replies") else {samples:length,sent:$sent,loss_pct:(100*(1-length/$sent)),mean_ms:(add/length),p50_ms:$x[(length*0.5|floor)],p95_ms:$x[(length*0.95|floor)]} end'
}
write_state running idle 'Measuring idle latency on the selected WAN.'
ping -n -I "$dev" -i 0.2 -c 25 -W 1 -w 10 1.1.1.1 > "$scratch/idle.txt" 2>&1 || true
idle=$(summarize_ping "$scratch/idle.txt") || fail 'Too few idle ping replies. ICMP may be blocked; no grade was assigned.'
printf '%s' "$idle" > "$scratch/idle.json"
base=$(( $(date +%s) % 10 ))
for direction in download upload;do
    [ "$direction" != upload ] || base=$(((base+5)%10))
    write_state running "$direction" "Measuring latency during $direction. This uses Internet data."
    bytes=268435456;stat=rx_bytes
    if [ "$direction" = upload ];then bytes=67108864;stat=tx_bytes;fi
    attempt=0;ok=false
    while [ "$attempt" -lt 10 ];do
        port=$((5200+(base+attempt)%10));attempt=$((attempt+1))
        ping -n -I "$dev" -i 0.2 -c 100 -W 1 -w 16 1.1.1.1 > "$scratch/$direction-ping.txt" 2>&1 &
        ping_pid=$!
        start_bytes=$(cat "/sys/class/net/$dev/statistics/$stat" 2>/dev/null) || start_bytes=0
        if [ "$direction" = download ];then
            iperf3 -4 --bind-dev "$dev" -c ping.online.net -p "$port" --connect-timeout 3000 -t 8 -R -J > "$scratch/$direction-load.json" 2>/dev/null &
        else
            iperf3 -4 --bind-dev "$dev" -c ping.online.net -p "$port" --connect-timeout 3000 -t 8 -J > "$scratch/$direction-load.json" 2>/dev/null &
        fi
        load_pid=$!
        (exec 7>&- 8>&- 9>&-;n=0
            while [ "$n" -lt 60 ];do
                sleep 0.2;n=$((n+1))
                current_bytes=$(cat "/sys/class/net/$dev/statistics/$stat" 2>/dev/null) || current_bytes=$start_bytes
                [ "$((current_bytes-start_bytes))" -lt "$bytes" ] || break
            done
            kill -INT "$load_pid" 2>/dev/null || true;sleep 2;kill -KILL "$load_pid" 2>/dev/null || true) </dev/null >/dev/null 2>&1 &
        watch_pid=$!
        wait "$load_pid" 2>/dev/null || true;load_pid=''
        kill "$watch_pid" 2>/dev/null || true;wait "$watch_pid" 2>/dev/null || true;watch_pid=''
        kill -INT "$ping_pid" 2>/dev/null || true;wait "$ping_pid" 2>/dev/null || true;ping_pid=''
        if jq -e '((.end.sum_received|select(.bytes>0))//.end.sum_sent//{}).bytes>100000' "$scratch/$direction-load.json" >/dev/null 2>&1;then ok=true;break;fi
        # Busy/connect failures sent no useful load; try another published port.
        jq -e '(.error//"")|contains("busy") or contains("connect") or contains("closed")' "$scratch/$direction-load.json" >/dev/null 2>&1 || break
    done
    [ "$ok" = true ] || fail 'The public iPerf server was unavailable or the load failed. No grade was assigned; try again later.'
    latency=$(summarize_ping "$scratch/$direction-ping.txt") || fail 'Too few loaded ping samples. The transfer may have finished too quickly; no grade was assigned.'
    jq -n --argjson latency "$latency" --slurpfile load "$scratch/$direction-load.json" \
      '$load[0].end as $ending|(($ending.sum_received|select(.bytes>0))//$ending.sum_sent) as $rate|{latency:$latency,mbps:($rate.bits_per_second/1000000),seconds:$rate.seconds,bytes:$rate.bytes}' > "$scratch/$direction.json" || fail 'Could not read load measurements.'
done
jq -n --arg dev "$dev" --argjson config "$config" --argjson active "$active" --argjson start "$started" --argjson ending "$(date +%s)" \
  --slurpfile idle "$scratch/idle.json" --slurpfile down "$scratch/download.json" --slurpfile up "$scratch/upload.json" '
  ($down[0].latency.mean_ms-$idle[0].mean_ms) as $d|($up[0].latency.mean_ms-$idle[0].mean_ms) as $u|([$d,$u,0]|max) as $worst|
  ($down[0].seconds>=5 and $up[0].seconds>=5 and $idle[0].loss_pct<=10 and $down[0].latency.loss_pct<=10 and $up[0].latency.loss_pct<=10) as $valid|
  {status:(if $valid then "complete" else "incomplete" end),device:$dev,config:$config,sqm_active:$active,started_at:$start,finished_at:$ending,
    idle:$idle[0],download:$down[0],upload:$up[0],download_added_ms:$d,upload_added_ms:$u,worst_added_ms:$worst,
    grade:(if $valid|not then null elif $worst<5 then "A+" elif $worst<30 then "A" elif $worst<60 then "B" elif $worst<200 then "C" elif $worst<400 then "D" else "F" end),
    message:(if $valid then "Indicative router-originated ICMP/iPerf result, not a Waveform certification or proof of shaping every accelerated client flow." else "Load was too brief or packet loss exceeded ten percent. No grade assigned." end)}' > "$state.new" || fail 'Could not calculate test results.'
mv "$state.new" "$state" || fail 'Could not save test results.'
if [ "${QMI_SQM_INTERNAL:-}" != smart ];then
    case "$active" in true) cp "$state" "$QM_RUN/sqm-test-after.json";;false) cp "$state" "$QM_RUN/sqm-test-before.json";;esac
fi
finished=true
