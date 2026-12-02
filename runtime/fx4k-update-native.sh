#!/bin/sh
# Signed CustomGUI updates; state is private and never accepts a URL or command.
fx4k_state=$QM_RUN/fx4k-update-status.json
fx4k_release=$QM_ROOT/state/fx4k-release
fx4k_client=/data/.fx4k-updates/fx4k-update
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
    state=$(cat "$fx4k_state" 2>/dev/null) || state='{}'
    printf '%s' "$state" | jq -e 'type=="object"' >/dev/null 2>&1 || state='{}'
    case "$(printf '%s' "$state" | jq -r '.phase//""')" in checking|installing)
        if [ "$(( $(date +%s) - $(printf '%s' "$state" | jq -r '.updated_at//0') ))" -gt 15 ] &&
           ! ubus call service list '{"name":"qmi-fx4k-update"}' 2>/dev/null | jq -e '.["qmi-fx4k-update"].instances.worker.running==true' >/dev/null; then
            state=$(printf '%s' "$state" | jq '.+{phase:"failed",message:"The update was interrupted. Check for updates again, or follow the recovery guide."}')
        fi
    esac
    published=$(printf '%s' "$state" | jq -r '.published_version//""')
    available=false
    if [ -n "$published" ] && [ -n "$current" ] &&
       awk -v candidate="$published" -v installed="$current" 'BEGIN {
           split(candidate,a,/[.+-]/); split(installed,b,/[.+-]/)
           for(i=1;i<=6;i++){if(i==4)continue;if((a[i]+0)>(b[i]+0))exit 0;if((a[i]+0)<(b[i]+0))exit 1}exit 1
       }'; then available=true; fi
    jq -n --arg current "$current" --argjson enrolled "$enrolled" --argjson available "$available" --argjson state "$state" \
      '{success:true,enrolled:$enrolled,current_version:$current,update_available:$available,phase:($state.phase//"idle"),action:($state.action//""),published_version:($state.published_version//""),message:($state.message//""),updated_at:($state.updated_at//null)}'
}
