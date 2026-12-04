#!/bin/sh
# QMI-REBOOT-RECORDER-1. Independent, local-only recorder with bounded persistence.
PATH=/opt/nvtl/bin:/usr/sbin:/usr/bin:/sbin:/bin;export PATH
LD_LIBRARY_PATH=/opt/nvtl/lib:/opt/nvtl/data/branding/lib;export LD_LIBRARY_PATH
umask 077
rr_base=${RR_BASE:-/data/qmi-reboot-recorder}
rr_boot_file=${RR_BOOT_FILE:-/proc/sys/kernel/random/boot_id}
rr_uptime_file=${RR_UPTIME_FILE:-/proc/uptime}
rr_limit=262144
rr_valid(){ [ ! -L "$rr_base" ] && [ -d "$rr_base" ] && [ "$(stat -c %u "$rr_base")" = 0 ] && [ "$(cat "$rr_base/QMI-REBOOT-RECORDER-1" 2>/dev/null)" = 1 ]; }
rr_id(){ case "$1" in ''|*[!0-9a-f-]*) return 1;;esac;[ "${#1}" = 36 ]; }
rr_seed_heartbeat(){
    jq -n --arg boot "$(cat "$rr_boot_file")" --argjson utc "$(date +%s)" --argjson uptime "$(cut -d. -f1 "$rr_uptime_file")" '{boot_id:$boot,utc:$utc,uptime_seconds:$uptime,initializing:true}' > "$rr_base/heartbeat.new" && mv "$rr_base/heartbeat.new" "$rr_base/heartbeat.json"
}
rr_rotate(){
    local file=$1 n
    [ ! -L "$file" ] || return 1
    [ ! -f "$file" ] || [ "$(stat -c %s "$file")" -lt "$rr_limit" ] || {
        for n in 3 2 1;do [ ! -e "$file.$n" ] || { [ ! -L "$file.$n" ] && mv "$file.$n" "$file.$((n+1))"; } || return 1;done
        mv "$file" "$file.1" || return 1
        # Keep three rotated copies plus the current file.
        [ ! -L "$file.4" ] && rm -f "$file.4"
    }
}
rr_event(){
    rr_valid || return 1
    (exec 6>"$rr_base/events.lock";flock 6 || exit 1
     rr_rotate "$rr_base/events.jsonl" || exit 1
     jq -cn --arg boot "$(cat "$rr_boot_file")" --arg kind "$1" --arg text "$(printf '%s' "${2:-}" | head -c 1024)" --argjson utc "$(date +%s)" --argjson uptime "$(cut -d. -f1 "$rr_uptime_file")" \
       '{boot_id:$boot,utc:$utc,uptime_seconds:$uptime,kind:$kind,text:$text}' >> "$rr_base/events.jsonl")
}
rr_query(){
    local name=$1 pid guard rc
    command -v mcud_cli >/dev/null || { printf unavailable;return; }
    mcud_cli "$name" > "$rr_base/query-$name.tmp" 2>/dev/null & pid=$!
    (sleep 2;kill -TERM "$pid" 2>/dev/null || true) </dev/null >/dev/null 2>&1 & guard=$!
    wait "$pid" 2>/dev/null;rc=$?
    kill "$guard" 2>/dev/null || true;wait "$guard" 2>/dev/null || true
    if [ "$rc" = 0 ];then tr -d '\r' < "$rr_base/query-$name.tmp" | head -c 256;else printf timeout_or_unavailable;fi
    rm -f "$rr_base/query-$name.tmp"
}
rr_snapshot(){
    local boot up mem load battery charger capacity battery_info pd temps mode release tmp
    rr_valid || return 1
    boot=$(cat "$rr_boot_file");rr_id "$boot" || return 1
    up=$(cut -d. -f1 "$rr_uptime_file")
    mem=$(awk '/MemTotal:/{t=$2}/MemAvailable:/{a=$2}/MemFree:/{f=$2}END{printf "{\"total_kb\":%d,\"available_kb\":%d,\"free_kb\":%d}",t,a,f}' /proc/meminfo)
    load=$(awk '{printf "[%s,%s,%s]",$1,$2,$3}' /proc/loadavg)
    battery=$(rr_query is_battery_exists);charger=$(rr_query is_charger_exists)
    capacity=$(rr_query get_battery_capacity)
    battery_info=$(rr_query get_battery_info);pd=$(rr_query get_pd_status)
    temps=$(for tmp in /sys/class/thermal/thermal_zone*/temp;do [ ! -r "$tmp" ] || printf '%s %s\n' "${tmp%/temp}" "$(cat "$tmp" 2>/dev/null)";done | head -16 | jq -Rn '[inputs|split(" ")|{zone:(.[0]|split("/")|last),raw_temperature:.[1]}]')
    mode=$(jq -c '{enabled,mode:(.mode//"manual"),device,upload_kbps,download_kbps}' /data/qmanager-inseego/config/sqm.json 2>/dev/null) || mode=null
    release=$(cat /data/qmanager-inseego/state/fx4k-release 2>/dev/null) || release=unavailable
    jq -n --arg boot "$boot" --argjson uptime "$up" --argjson utc "$(date +%s)" --argjson memory "$mem" --argjson load "$load" --arg battery "$battery" --arg charger "$charger" --arg capacity "$capacity" --arg battery_info "$battery_info" --arg pd "$pd" --argjson thermal "$temps" --argjson sqm "$mode" --arg release "$release" \
      'def number: split("\n")|last|try tonumber catch null;
       ($battery|number) as $present | ($capacity|number) as $percent |
       {boot_id:$boot,utc:$utc,uptime_seconds:$uptime,memory:$memory,load_average:$load,thermal:$thermal,
        power:{battery_installed:(if $present==1 then true elif $present==0 then false else null end),battery_percent:(if $present==1 and $percent!=null and $percent>=0 and $percent<=100 then $percent else null end),battery_presence_raw:$battery,battery_capacity_raw:$capacity,charger_presence_raw:$charger,battery_info_raw:$battery_info,pd_status_raw:$pd},sqm:$sqm,release:$release}' > "$rr_base/heartbeat.new" && mv "$rr_base/heartbeat.new" "$rr_base/heartbeat.json" || return 1
    rr_rotate "$rr_base/snapshots.jsonl" && jq -c . "$rr_base/heartbeat.json" >> "$rr_base/snapshots.jsonl"
}
rr_boot(){
    local boot previous old dir f name count
    rr_valid || return 1
    [ ! -L "$rr_base/boots" ] || return 1
    mkdir -p "$rr_base/boots"
    boot=$(cat "$rr_boot_file");rr_id "$boot" || return 1
    previous=$(jq -c 'select(type=="object")' "$rr_base/heartbeat.json" 2>/dev/null) || previous=null
    [ -n "$previous" ] || previous=null
    old=$(printf '%s' "$previous" | jq -r '.boot_id//""')
    [ "$boot" != "$old" ] || return 0
    dir=$rr_base/boots/$boot
    [ ! -L "$dir" ] || return 1
    mkdir -p "$dir"
    [ ! -f "$dir/boot.json" ] || { rr_seed_heartbeat;return; }
    jq -n --arg boot "$boot" --argjson previous "$previous" --argjson utc "$(date +%s)" --argjson uptime "$(cut -d. -f1 "$rr_uptime_file")" \
      '{boot_id:$boot,observed_at_utc:$utc,observed_uptime_seconds:$uptime,previous_heartbeat:$previous,
        kind:(if $previous==null then "first_observation" else "reboot_observed" end),cause:"Not established. Inspect the preserved evidence; a log gap alone does not prove power loss."}' > "$dir/boot.json"
    for f in events.jsonl snapshots.jsonl;do [ ! -f "$rr_base/$f" ] || tail -c 32768 "$rr_base/$f" > "$dir/prior-$f.tail";done
    count=0
    for f in /sys/fs/pstore/*;do
        [ -f "$f" ] && [ ! -L "$f" ] || continue
        name=${f##*/};case "$name" in ''|*[!A-Za-z0-9_.-]*) continue;;esac
        count=$((count+1));[ "$count" -le 4 ] || break
        tail -c 65536 "$f" > "$dir/pstore-$name"
    done
    # Only prune our UUID-named boot folders; never follow symlinks.
    count=0
    for f in $(ls -dt "$rr_base/boots"/* 2>/dev/null);do
        name=${f##*/};rr_id "$name" || continue
        [ -d "$f" ] && [ ! -L "$f" ] || continue
        count=$((count+1));[ "$count" -le 8 ] || rm -rf "$rr_base/boots/$name"
    done
    rr_event boot_observed "Current boot $boot; previous observed boot ${old:-none}; cause unconfirmed."
    rr_seed_heartbeat
    sync
}
rr_relevant(){
    # Ignore audit messages about our own files; the directory name contains
    # "reboot" and would otherwise be mistaken for a native restart event.
    case "$1" in *'/qmi-reboot-recorder/'*) return 1;;esac
    printf '%s\n' "$1" | grep -Eiq 'watchdog.*(fail|expir|timeout|reset|reboot|unresponsive)|kernel panic|out of memory|oom-kill|thermal.*(critical|shutdown)|reboot|shutting down|power.?off|reset.reason|restart.reason|pon.reason|Battery Capacity|battery.*(absent|removed|detect)|charger.*(connect|disconnect)'
}
rr_bootstrap(){
    rr_valid || return 1
    rr_boot || return 1
    spec=$(jq -cn --arg script "$rr_base/engine.sh" '{name:"qmi-reboot-recorder",instances:{snapshots:{command:["/bin/sh",$script,"periodic"],respawn:["3600","5","3"],stdout:false,stderr:false},events:{command:["/bin/sh",$script,"events"],respawn:["3600","5","3"],stdout:false,stderr:false}}}')
    ubus call service set "$spec" >/dev/null
}
case "${1:-library}" in
library) ;;
bootstrap|start|boot) rr_bootstrap;;
periodic)
    rr_valid || exit 1
    exec 9>"$rr_base/snapshot.lock";flock -n 9 || exit 1
    rr_boot || exit 1
    trap 'rr_event recorder_stopped "Snapshot recorder stopped; this does not itself prove a router shutdown.";exit' INT TERM
    cycle=0
    while :;do rr_snapshot || true;cycle=$((cycle+1));if [ "$cycle" -ge 4 ];then sync;cycle=0;fi;sleep 15;done;;
events)
    rr_valid || exit 1
    exec 9>"$rr_base/stream.lock";flock -n 9 || exit 1
    # Keep only diagnostic/power events; never request credentials or activation codes.
    # The reader is a direct child: stop it on TERM so it cannot retain our lock.
    fifo="$rr_base/event-stream.fifo"
    [ ! -L "$fifo" ] || exit 1
    rm -f "$fifo";mkfifo -m 600 "$fifo" || exit 1
    trap 'kill "$reader" 2>/dev/null || true;wait "$reader" 2>/dev/null || true;rm -f "$fifo";exit' INT TERM EXIT
    logread -f > "$fifo" 2>/dev/null 9>&- & reader=$!
    while IFS= read -r line;do
        if rr_relevant "$line";then rr_event native_event "$line";fi
    done < "$fifo";;
shutdown) rr_event shutdown_hook "An orderly shutdown hook was invoked; this is evidence of a requested shutdown path, not its initiator.";sync;;
stop) rr_event recorder_stop_requested 'Recorder service stop requested.';ubus call service delete '{"name":"qmi-reboot-recorder"}' >/dev/null 2>&1;;
*) exit 2;;
esac
