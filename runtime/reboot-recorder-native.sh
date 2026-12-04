#!/bin/sh
rr_root=/data/qmi-reboot-recorder
rr_marker=QMI-REBOOT-RECORDER-1
rr_owned(){ [ ! -L "$rr_root" ] && [ -d "$rr_root" ] && [ "$(stat -c %u "$rr_root")" = 0 ] && [ "$(cat "$rr_root/$rr_marker" 2>/dev/null)" = 1 ]; }
rr_hook(){
    local path=$1 mode=$2
    if [ -e "$path" ] || [ -L "$path" ];then
        [ ! -L "$path" ] && grep -qx '# QMI-REBOOT-RECORDER-1' "$path" || return 1
    fi
    [ ! -e "$path.new" ] && [ ! -L "$path.new" ] || return 1
    # Vendor run-level snippets may be sourced into their dispatcher. An exec
    # here would replace it and skip the rest of startup/shutdown.
    printf '%s\n' '#!/bin/sh' '# QMI-REBOOT-RECORDER-1' "/bin/sh $rr_root/engine.sh $mode" > "$path.new" && chmod 755 "$path.new" && mv "$path.new" "$path"
}
rr_install(){
    local path
    if [ ! -e "$rr_root" ];then mkdir -m 700 "$rr_root" && printf '1\n' > "$rr_root/$rr_marker" || return 1;fi
    rr_owned || return 1
    for path in engine.sh engine.sh.new;do [ ! -L "$rr_root/$path" ] || return 1;done
    if [ ! -f "$rr_root/engine.sh" ] || ! cmp -s "$QM_ROOT/reboot-recorder-engine.sh" "$rr_root/engine.sh";then
        cp "$QM_ROOT/reboot-recorder-engine.sh" "$rr_root/engine.sh.new" && chmod 700 "$rr_root/engine.sh.new" && mv "$rr_root/engine.sh.new" "$rr_root/engine.sh" || return 1
        ubus call service delete '{"name":"qmi-reboot-recorder"}' >/dev/null 2>&1 || true
    fi
    for path in /etc/rc3.d/S93qmi-reboot-recorder /etc/rc4.d/S93qmi-reboot-recorder;do
        [ ! -d "${path%/*}" ] || rr_hook "$path" bootstrap || return 1
    done
    for path in /etc/rc0.d/K20qmi-reboot-recorder /etc/rc6.d/K20qmi-reboot-recorder;do
        [ ! -d "${path%/*}" ] || rr_hook "$path" shutdown || return 1
    done
    /bin/sh "$rr_root/engine.sh" bootstrap
}
rr_status(){
    local heartbeat=null boots='[]' events='[]' service='{}' installed=false
    if rr_owned;then
        installed=true
        heartbeat=$(jq -c . "$rr_root/heartbeat.json" 2>/dev/null) || heartbeat=null
        boots=$(for path in "$rr_root"/boots/*/boot.json;do [ ! -f "$path" ] || [ -L "$path" ] || cat "$path";done | jq -s --arg boot "$(jq -r '.boot_id//empty' "$rr_root/heartbeat.json" 2>/dev/null)" 'sort_by([(.boot_id==$boot),.observed_at_utc])|reverse') || boots='[]'
        events=$(tail -n 60 "$rr_root/events.jsonl" 2>/dev/null | jq -s .) || events='[]'
    fi
    service=$(ubus call service list '{"name":"qmi-reboot-recorder"}' 2>/dev/null) || service='{}'
    jq -n --argjson installed "$installed" --argjson heartbeat "$heartbeat" --argjson boots "$boots" --argjson events "$events" --argjson service "$service" \
      '{success:true,installed:$installed,running:($service["qmi-reboot-recorder"].instances.snapshots.running==true and $service["qmi-reboot-recorder"].instances.events.running==true),heartbeat:$heartbeat,boots:$boots,events:$events,
        note:"Local persistent recording. First observation is not a newly detected reboot. Cause remains unconfirmed unless the preserved evidence identifies it. Sudden power loss can erase the last buffered seconds."}'
}
