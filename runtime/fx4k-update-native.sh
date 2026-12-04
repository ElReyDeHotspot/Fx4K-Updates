#!/bin/sh
# Signed QManager updates; state is private and never accepts a URL or command.
fx4k_state=$QM_RUN/fx4k-update-status.json
fx4k_release=$QM_ROOT/state/fx4k-release
fx4k_client=/data/.fx4k-updates/fx4k-update
fx4k_auto_config=$QM_ROOT/config/fx4k-auto-update.json
fx4k_auto_state=$QM_ROOT/state/fx4k-auto-update.json
fx4k_json(){
    local value
    if value=$(jq -cs 'if length==1 and (.[0]|type)=="object" then .[0] else {} end' "$1" 2>/dev/null) && [ -n "$value" ];then printf '%s\n' "$value";else echo '{}';fi
}
fx4k_newer(){
    printf '%s\n%s\n' "$1" "$2" | grep -Eqv '^[0-9]+\.[0-9]+\.[0-9]+\+inseego\.[0-9]+-[0-9]+$' && return 1
    awk -v candidate="$1" -v installed="$2" 'BEGIN {split(candidate,a,/[.+-]/);split(installed,b,/[.+-]/);for(i=1;i<=6;i++){if(i==4)continue;if((a[i]+0)>(b[i]+0))exit 0;if((a[i]+0)<(b[i]+0))exit 1}exit 1}'
}
fx4k_auto_enabled(){ [ ! -L "$fx4k_auto_config" ] && jq -e '.schema==1 and .enabled==true and (.interval_hours==24 or .interval_hours==72 or .interval_hours==168)' "$fx4k_auto_config" >/dev/null 2>&1; }
fx4k_auto_save(){
    [ ! -L "$fx4k_auto_config" ] && [ ! -L "$fx4k_auto_config.new" ] || return 1
    jq -n --argjson enabled "$1" --argjson hours "$2" --argjson at "$(date +%s)" '{schema:1,enabled:$enabled,interval_hours:$hours,enabled_at:$at}' > "$fx4k_auto_config.new" && chmod 600 "$fx4k_auto_config.new" && mv "$fx4k_auto_config.new" "$fx4k_auto_config" && sync
}
fx4k_auto_record(){
    local hours at
    hours=$(fx4k_json "$fx4k_auto_config" | jq -r '.interval_hours//24');at=$(date +%s)
    jq -n --argjson at "$at" --argjson delay "$1" --arg result "$2" '{last_attempt:$at,next_attempt:($at+$delay),result:$result}' > "$fx4k_auto_state.new" && chmod 600 "$fx4k_auto_state.new" && mv "$fx4k_auto_state.new" "$fx4k_auto_state"
}
fx4k_auto_due(){
    fx4k_auto_enabled || return 1
    [ -s "$fx4k_release" ] && [ -x "$fx4k_client" ] || return 1
    [ "$2" -ge 300 ] || return 1
    jq -ne --argjson now "$1" --argjson config "$(fx4k_json "$fx4k_auto_config")" --argjson state "$(fx4k_json "$fx4k_auto_state")" '
      def number:if type=="number" then . else 0 end;
      ($config.enabled_at|number) as $enabled | ($state.last_attempt|number) as $last | ($state.next_attempt|number) as $next |
      (($enabled>$now or $now-$enabled>=300) and ($last>$now or $now>=$next))' >/dev/null
}
fx4k_auto_bind(){
    # Monitor is separate from the updater: stopping/reloading it never kills an install.
    ubus call service delete '{"name":"qmi-fx4k-auto"}' >/dev/null 2>&1 || true
    fx4k_auto_enabled || return 0
    local spec
    spec=$(jq -cn --arg root "$QM_ROOT" '{name:"qmi-fx4k-auto",instances:{monitor:{command:["/bin/sh",$root+"/fx4k-auto-monitor.sh"],respawn:["3600","10","3"],stdout:false,stderr:false}}}')
    ubus call service set "$spec" >/dev/null
}
fx4k_auto_once(){
  (
    fx4k_auto_due "$(date +%s)" "$(cut -d. -f1 /proc/uptime)" || exit 0
    exec 8>"$QM_RUN/fx4k-update-start.lock";flock -n 8 || exit 0
    exec 9>"$QM_RUN/fx4k-update-job.lock";flock -n 9 || exit 0
    ubus call service list '{"name":"qmi-fx4k-update"}' | jq -e '.["qmi-fx4k-update"].instances.worker.running==true' >/dev/null && exit 0
    fx4k_write checking auto '' 'Scheduled QManager software update check.' || exit 1
    . "$QM_ROOT/network.sh"
    command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/fx4k-update-worker.sh","auto"]')
    net_spawn qmi-fx4k-update "$command"
  )
}
fx4k_write() {
    jq -n --arg phase "$1" --arg action "$2" --arg published "${3:-}" --arg message "${4:-}" --argjson at "$(date +%s)" \
      '{phase:$phase,action:$action,published_version:$published,message:$message,updated_at:$at}' > "$fx4k_state.new" && mv "$fx4k_state.new" "$fx4k_state"
}
fx4k_status() {
    local current hash state published available enrolled
    current=''; hash=''; enrolled=false
    if [ -f "$fx4k_release" ] && [ ! -L "$fx4k_release" ] && [ -x "$fx4k_client" ] && [ ! -L "$fx4k_client" ]; then
        read -r current hash < "$fx4k_release" || current=''
        [ -z "$current" ] || enrolled=true
    fi
    state=$(fx4k_json "$fx4k_state")
    case "$(printf '%s' "$state" | jq -r '.phase//""')" in checking|installing)
        if [ "$(( $(date +%s) - $(printf '%s' "$state" | jq -r '.updated_at//0') ))" -gt 15 ] &&
           ! ubus call service list '{"name":"qmi-fx4k-update"}' 2>/dev/null | jq -e '.["qmi-fx4k-update"].instances.worker.running==true' >/dev/null; then
            state=$(printf '%s' "$state" | jq '.+{phase:"failed",message:"The update was interrupted. Check for updates again, or follow the recovery guide."}')
        fi
    esac
    published=$(printf '%s' "$state" | jq -r '.published_version//""')
    available=false
    if fx4k_newer "$published" "$current";then available=true;fi
    jq -n --arg current "$current" --argjson enrolled "$enrolled" --argjson available "$available" --argjson state "$state" --argjson auto "$(fx4k_json "$fx4k_auto_config")" --argjson schedule "$(fx4k_json "$fx4k_auto_state")" \
      '{success:true,enrolled:$enrolled,current_version:$current,update_available:$available,phase:($state.phase//"idle"),action:($state.action//""),published_version:($state.published_version//""),message:($state.message//""),updated_at:($state.updated_at//null),auto_update:{enabled:($auto.schema==1 and $auto.enabled==true),interval_hours:($auto.interval_hours//24),enabled_at:($auto.enabled_at//null),last_attempt:($schedule.last_attempt//null),next_attempt:($schedule.next_attempt//null),last_result:($schedule.result//null)}}'
}
