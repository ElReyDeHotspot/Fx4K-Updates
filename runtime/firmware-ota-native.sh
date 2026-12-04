#!/bin/sh
# QMI-INSEEGO-1: redirect configured firmware OTA servers; never stop fotad.
ota_config=$QM_ROOT/config/firmware-ota.json
# One-time update policy; later explicit OTA ON remains a saved user choice.
ota_default_marker=$QM_ROOT/state/firmware-ota-default-off-v1.json
ota_default_applied(){ [ ! -L "$ota_default_marker" ] && jq -e '.schema==1 and .applied==true' "$ota_default_marker" >/dev/null 2>&1; }
ota_default_record(){
    [ ! -L "$ota_default_marker" ] && [ ! -e "$ota_default_marker.new" ] && [ ! -L "$ota_default_marker.new" ] || return 1
    jq -n --argjson at "$(date +%s)" '{schema:1,applied:true,updated_at:$at}' > "$ota_default_marker.new" && chmod 600 "$ota_default_marker.new" && mv "$ota_default_marker.new" "$ota_default_marker"
}
ota_default_target=/opt/nvtl/etc/nua/config.xml
ota_brand_target=/data/nvtldata/data/branding/etc/nua/config.xml
ota_select(){
    case "$1" in
    default) ota_target=$ota_default_target;ota_backup=$QM_ROOT/state/firmware-ota-url-backup;ota_xml=$QM_ROOT/config/firmware-ota-url.xml;;
    branding) ota_target=$ota_brand_target;ota_backup=$QM_ROOT/state/firmware-ota-brand-url-backup;ota_xml=$QM_ROOT/config/firmware-ota-brand-url.xml;;
    *) return 1;;esac
    ota_meta=$ota_backup/manifest.json
}
ota_ids(){ printf '%s\n' default;[ ! -e "$ota_brand_target" ] && [ ! -d "$QM_ROOT/state/firmware-ota-brand-url-backup" ] || printf '%s\n' branding; }
ota_each(){ local id;for id in $(ota_ids);do ota_select "$id";"$@" || { ota_select default;return 1; };done;ota_select default; }
ota_select default
ota_vendor=/opt/nvtl/bin
ota_proc=/proc
ota_job=$QM_RUN/firmware-ota-job.json
ota_mounted_at=$QM_RUN/firmware-ota-mounted-at
ota_local='https://127.0.0.1:9'
ota_hooks(){ printf '%s\n' /etc/rc3.d/S94qmanager-ota /etc/rc4.d/S94qmanager-ota; }
ota_hook_text(){ printf '%s\n' '# QMI-INSEEGO-1: firmware OTA URL protection' "/bin/sh $QM_ROOT/firmware-ota-boot.sh"; }
ota_hook_ours(){ [ ! -L "$1" ] && [ -f "$1" ] && [ "$(cat "$1")" = "$(ota_hook_text)" ]; }
ota_hooks_ready(){ local p;for p in $(ota_hooks);do ota_hook_ours "$p" || return 1;done; }
ota_hash(){ sha256sum "$1" 2>/dev/null | awk '{print $1}'; }
ota_file_mounted(){ awk -v target="$ota_target" '$5==target{found=1}END{exit !found}' "$ota_proc/self/mountinfo"; }
ota_mount_ours_one(){
    ota_file_mounted && [ -f "$ota_xml" ] &&
      [ "$(stat -Lc '%d:%i' "$ota_target")" = "$(stat -Lc '%d:%i' "$ota_xml")" ] &&
      [ "$(ota_hash "$ota_target")" = "$(jq -r .blocked_sha256 "$ota_meta" 2>/dev/null)" ]
}
ota_pid(){ local p;p=$(pidof nuad 2>/dev/null) || return 1;case "$p" in ''|*[!0-9]*) return 1;;esac;printf '%s' "$p"; }
ota_loaded(){
    local p tick mounted
    p=$(ota_pid) || return 1
    [ "$(readlink "$ota_proc/$p/exe")" = "$ota_vendor/nuad" ] || return 1
    tick=$(awk '{print $22}' "$ota_proc/$p/stat")
    mounted=$(cat "$ota_mounted_at" 2>/dev/null) || return 1
    case "$tick:$mounted" in *[!0-9.:]*|:*) return 1;;esac
    awk -v tick="$tick" -v mounted="$mounted" 'BEGIN{exit !(tick/100+0.02>=mounted)}'
}
ota_original_valid(){
    local url count=0
    [ ! -L "$1" ] && [ -f "$1" ] || return 1
    for url in $(grep -oE 'https?://[^<[:space:]]+' "$1");do
        case "$url" in https://fota.production.nvtl.mifiupdates.com|https://fota.production.nvtl.mifiupdates.com/*|https://fota.test.nvtl.mifiupdates.com|https://fota.test.nvtl.mifiupdates.com/*) ;; *) return 1;;esac
        count=$((count+1))
    done
    [ "$count" = 19 ]
}
ota_meta_valid_one(){
    [ ! -L "$ota_backup" ] && [ -d "$ota_backup" ] && [ ! -L "$ota_meta" ] && [ ! -L "$ota_xml" ] || return 1
    jq -e '.marker=="QMI-INSEEGO-1-OTA-URL-1" and (.settings.poll==0 or .settings.poll==1)' "$ota_meta" >/dev/null || return 1
    ota_original_valid "$ota_backup/nua-config.xml" || return 1
    [ "$(ota_hash "$ota_backup/nua-config.xml")" = "$(jq -r .original_sha256 "$ota_meta")" ] &&
      [ "$(ota_hash "$ota_xml")" = "$(jq -r .blocked_sha256 "$ota_meta")" ] &&
      [ "$(grep -o 'https://127.0.0.1:9' "$ota_xml" | wc -l)" = 19 ]
}
ota_capable_one(){
    local p
    native_identity_guard && [ -x "$ota_vendor/nua_cli" ] && [ -x "$ota_vendor/nua.sh" ] && command -v chcon >/dev/null || return 1
    [ "$(readlink -f "$ota_target")" = "$ota_target" ] && [ "$(stat -c %u "$ota_target")" = 0 ] || return 1
    if ota_file_mounted;then ota_meta_valid_one && ota_mount_ours_one || return 1;else ota_original_valid "$ota_target" || return 1;fi
    for p in $(ota_hooks);do [ ! -e "$p" ] && [ ! -L "$p" ] || ota_hook_ours "$p" || return 1;done
}
ota_write(){ jq -n --arg phase "$1" --arg action "$2" --arg message "$3" --argjson at "$(date +%s)" '{phase:$phase,action:$action,message:$message,updated_at:$at}' > "$ota_job.new" && mv "$ota_job.new" "$ota_job"; }
ota_config_write(){ jq -n --argjson desired "$1" --argjson at "$(date +%s)" '{schema:3,desired_block:$desired,updated_at:$at}' > "$ota_config.new" && chmod 600 "$ota_config.new" && mv "$ota_config.new" "$ota_config"; }
ota_job_active(){
    ubus call service list '{}' 2>/dev/null | jq -e 'any([.["qmi-firmware-ota"],.["qmi-firmware-ota-default"]][];any(.instances[]?;.running==true))' >/dev/null
}
ota_status(){
    local desired=false blocked=false redirected=false persistent=false running=false capable=false enabled=false job
    jq -e '.desired_block==true' "$ota_config" >/dev/null 2>&1 && desired=true
    ota_mount_ours && redirected=true;ota_hooks_ready && persistent=true;ota_pid >/dev/null && running=true;ota_capable && capable=true
    if [ "$desired:$redirected:$persistent" = true:true:true ] && ota_loaded;then blocked=true;fi
    if [ "$desired:$redirected:$capable" = false:false:true ] && ota_each ota_original_view_one;then enabled=true;fi
    job=$(cat "$ota_job" 2>/dev/null) || job='{}'
    if printf '%s' "$job" | jq -e '.phase=="starting" or .phase=="running"' >/dev/null && [ "$(( $(date +%s)-$(printf '%s' "$job" | jq -r '.updated_at//0') ))" -gt 25 ] && ! ota_job_active;then
        job=$(printf '%s' "$job" | jq '.+{phase:"failed",message:"OTA control was interrupted. Refresh the verified state before retrying."}')
    fi
    jq -n --argjson desired "$desired" --argjson enabled "$enabled" --argjson blocked "$blocked" --argjson redirected "$redirected" --argjson persistent "$persistent" --argjson running "$running" --argjson capable "$capable" --argjson job "$job" --arg local "$ota_local" '{success:true,capable:$capable,desired_block:$desired,enabled:$enabled,blocked:$blocked,config_redirected:$redirected,persistent:$persistent,updater_running:$running,disabled_address:$local,job:$job,qmanager_updates_available:true}'
}
ota_run(){
    local seconds pid watcher rc
    seconds=$1;shift
    (exec 7>&- 8>&- 9>&-;"$@") > "$QM_RUN/firmware-ota-output" 2>/dev/null & pid=$!;ota_command_pid=$pid
    (sleep "$seconds";kill "$pid" 2>/dev/null;sleep 2;kill -9 "$pid" 2>/dev/null) 7>&- 8>&- 9>&- >/dev/null 2>&1 & watcher=$!;ota_watch_pid=$watcher
    wait "$pid";rc=$?;ota_command_pid='';kill "$watcher" 2>/dev/null;wait "$watcher" 2>/dev/null;ota_watch_pid='';return "$rc"
}
ota_poll_get(){ ota_run 8 "$ota_vendor/nua_cli" get_auto_poll_enabled && sed -n 's/^auto_poll_enabled=\[\([01]\)\].*/\1/p' "$QM_RUN/firmware-ota-output"; }
ota_poll_set(){
    local actual
    case "$1" in 0|1) ;; *) return 1;;esac
    ota_run 8 "$ota_vendor/nua_cli" set_auto_poll_enabled "$1" || return 1
    actual=$(ota_poll_get) || return 1
    [ "$actual" = "$1" ]
}
ota_idle(){
    local fota
    fota=$(ubus -t 5 call sysinterface.fota get_install_status '{}') || return 1
    printf '%s' "$fota" | jq -e '.status==0' >/dev/null || return 1
    ota_run 8 "$ota_vendor/nua_cli" status || return 1
    grep -q 'su_api_get_status returned 0 ' "$QM_RUN/firmware-ota-output" && grep -Eq '^state= *\[2\] \(SU_STATE_IDLE\)' "$QM_RUN/firmware-ota-output"
}
ota_snapshot_one(){
    local poll original blocked staging
    [ ! -e "$ota_backup" ] || { ota_meta_valid_one;return; }
    ota_original_valid "$ota_target" || return 1
    poll=$(ota_poll_get) || return 1;case "$poll" in 0|1) ;; *) return 1;;esac
    staging=$ota_backup.new
    [ ! -e "$staging" ] && [ ! -L "$staging" ] && [ ! -e "$ota_xml" ] && [ ! -L "$ota_xml" ] || return 1
    mkdir "$staging" && chmod 700 "$staging" || return 1
    cp -p "$ota_target" "$staging/nua-config.xml" || return 1
    sed -e 's@https://fota\.production\.nvtl\.mifiupdates\.com@https://127.0.0.1:9@g' -e 's@https://fota\.test\.nvtl\.mifiupdates\.com@https://127.0.0.1:9@g' "$ota_target" > "$ota_xml" || return 1
    chmod "$(stat -c %a "$ota_target")" "$ota_xml" && chcon --reference="$ota_target" "$ota_xml" || return 1
    original=$(ota_hash "$staging/nua-config.xml");blocked=$(ota_hash "$ota_xml")
    jq -n --arg original "$original" --arg blocked "$blocked" --argjson poll "$poll" '{marker:"QMI-INSEEGO-1-OTA-URL-1",original_sha256:$original,blocked_sha256:$blocked,settings:{poll:$poll}}' > "$staging/manifest.json" && chmod 600 "$staging/manifest.json" && mv "$staging" "$ota_backup" && ota_meta_valid_one
}
ota_install_hooks(){
    local p
    for p in $(ota_hooks);do
        if [ -e "$p" ] || [ -L "$p" ];then ota_hook_ours "$p" || return 1;continue;fi
        [ ! -e "$p.qmanager-ota-new" ] && [ ! -L "$p.qmanager-ota-new" ] || return 1
        ota_hook_text > "$p.qmanager-ota-new" && chmod 644 "$p.qmanager-ota-new" && mv "$p.qmanager-ota-new" "$p" || return 1
    done
}
ota_remove_hooks(){ local p;for p in $(ota_hooks);do [ ! -e "$p" ] && [ ! -L "$p" ] || { ota_hook_ours "$p" && rm "$p"; } || return 1;done; }
ota_mount_one(){
    ota_meta_valid_one || return 1
    if ota_file_mounted;then ota_mount_ours_one || return 1
    else [ "$(ota_hash "$ota_target")" = "$(jq -r .original_sha256 "$ota_meta")" ] && mount --bind "$ota_xml" "$ota_target" || return 1;ota_new_mount=true;fi
}
ota_unmount_one(){
    if ota_file_mounted;then ota_mount_ours_one && umount "$ota_target" || return 1;fi
    [ "$(ota_hash "$ota_target")" = "$(jq -r .original_sha256 "$ota_meta")" ]
}
ota_mount_ours(){ ota_each ota_mount_ours_one; }
ota_meta_valid(){ ota_each ota_meta_valid_one; }
ota_capable(){ ota_each ota_capable_one; }
ota_original_view_one(){ ! ota_file_mounted && ota_original_valid "$ota_target"; }
ota_snapshot(){ ota_each ota_snapshot_one; }
ota_mount_apply(){
    ota_new_mount=false
    ota_each ota_mount_one || return 1
    if [ "$ota_new_mount" = true ] || [ ! -f "$ota_mounted_at" ];then cut -d' ' -f1 "$ota_proc/uptime" > "$ota_mounted_at.new" && mv "$ota_mounted_at.new" "$ota_mounted_at";fi
}
ota_unmount(){ ota_each ota_unmount_one && rm -f "$ota_mounted_at"; }
ota_discard_snapshot_one(){ rm -f "$ota_backup/nua-config.xml" "$ota_meta" "$ota_xml" && rmdir "$ota_backup"; }
ota_reload(){
    local before after n=0
    before=$(ota_pid 2>/dev/null) || before=''
    ota_run 25 /bin/sh "$ota_vendor/nua.sh" restart || return 1
    while :;do
        after=$(ota_pid 2>/dev/null) || after=''
        [ -n "$after" ] && [ "$after" != "$before" ] && return 0
        n=$((n+1));[ "$n" -lt 15 ] || return 1;sleep 1
    done
}
ota_block(){
    if ota_meta_valid && ota_mount_ours && ota_hooks_ready && ota_loaded;then ota_poll_set 0 && ota_config_write true;return;fi
    ota_idle || { message='The firmware updater is busy or initializing. Wait until it is idle; no reload was requested.';return 1; }
    ota_snapshot && ota_install_hooks || { message='Could not save or protect the firmware OTA URL configuration.';return 1; }
    ota_poll_set 0 || { message='Could not verify that automatic OTA polling is off.';return 1; }
    ota_config_write true && ota_mount_apply || { message='Could not apply the FOTA URL override. Check protection status before retrying.';return 1; }
    if ! ota_reload || ! ota_loaded;then
        # Never leave the device without its normal updater service after a failed
        # reload. Keep polling disabled; restore the original startup/config view.
        ota_unmount >/dev/null 2>&1 || true;ota_remove_hooks >/dev/null 2>&1 || true;ota_config_write false
        ota_run 10 /bin/sh "$ota_vendor/nua.sh" start >/dev/null 2>&1 || true
        message='The updater did not reload correctly. The original configuration/startup view was restored and polling remains off.';return 1
    fi
    sync
}
ota_allow(){
    ota_meta_valid || { message='The saved FOTA configuration is missing or invalid. No unknown mount was removed.';return 1; }
    ota_idle || { message='The firmware updater is busy or initializing. Wait until it is idle before turning OTA on.';return 1; }
    ota_unmount || { message='Could not restore the original FOTA configuration view. No vendor file was overwritten.';return 1; }
    ota_poll_set "$(jq -r .settings.poll "$ota_meta")" || { message='The original addresses are visible, but restoring the saved polling setting is unverified.';return 1; }
    ota_remove_hooks && ota_config_write false && ota_reload || { message='The original addresses were restored, but the updater reload is unverified.';return 1; }
    ota_each ota_discard_snapshot_one && sync
}
ota_boot(){
    jq -e '.schema==3 and .desired_block==true' "$ota_config" >/dev/null 2>&1 || return 0
    # Called immediately before the normal NUA start; no modem/IPC calls here.
    ota_mount_apply
}
