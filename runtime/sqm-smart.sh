#!/bin/sh
# Bounded, on-demand calibration. Commit one verified profile or restore the prior state.
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/network.sh"
. "$QM_ROOT/sqm-native.sh"
smart_lib=${QMI_SQM_SMART_LIB:-$QM_ROOT}
. "$smart_lib/sqm-smart-policy.sh"
umask 077
state=$QM_RUN/sqm-smart.json
scratch=$QM_RUN/sqm-smart-data
cancel=$QM_RUN/sqm-smart-cancel
committed=false;changed=false;finished=false;child=''
smart_write(){ jq -n --arg status "$1" --arg phase "$2" --arg message "$3" --argjson probes "${probes:-0}" '{status:$status,phase:$phase,message:$message,probes:$probes,max_probes:6}' > "$state.new" && mv "$state.new" "$state"; }
smart_restore(){
    [ "$changed" = true ] || return 0
    sqm_stop || return 1
    printf '%s\n' "$original" > "$sqm_config.new" && mv "$sqm_config.new" "$sqm_config" || return 1
    if [ "$was_active" = true ];then sqm_attach "$old_dev" "$old_up" "$old_down" || return 1;fi
}
smart_cleanup(){
    if [ -n "$child" ];then kill -TERM "$child" 2>/dev/null || true;wait "$child" 2>/dev/null || true;fi
    if [ "$committed" != true ];then
        if ! smart_restore;then smart_write error recovery 'Restoration could not be verified. Inspect SQM before continuing.';return;fi
    fi
    [ "$finished" = true ] || smart_write error interrupted 'Smart Tune stopped. Previous SQM settings were restored.'
}
smart_fail(){ smart_write error failed "$1";finished=true;exit 1; }
smart_lock(){ local n=0;until flock -n "$1";do n=$((n+1));[ "$n" -lt 50 ] || return 1;sleep 0.1;done; }
exec 9>"$QM_RUN/sqm-smart.lock";flock -n 9 || exit 1
trap smart_cleanup EXIT
trap 'exit 1' INT TERM
exec 8>"$QM_RUN/deploy.lock";smart_lock 8 || smart_fail 'A QManager update is running.'
exec 7>"$QM_RUN/network-write.lock";smart_lock 7 || smart_fail 'A network or SIM operation is running.'
original=$(sqm_read_config) || smart_fail 'Saved SQM settings are invalid.'
old_dev=$(printf '%s' "$original" | jq -r .device);old_up=$(printf '%s' "$original" | jq -r .upload_kbps);old_down=$(printf '%s' "$original" | jq -r .download_kbps)
was_active=false;sqm_ready && was_active=true
dev=$(jq -er .device "$QM_RUN/sqm-smart-request.json") || smart_fail 'Missing WAN selection.'
sqm_device_valid "$dev" || smart_fail 'Invalid WAN selection.'
if [ "$was_active" = true ] && [ "$old_dev" != "$dev" ];then smart_fail 'Disable SQM on the other WAN before tuning this one.';fi
mkdir -p "$scratch" || smart_fail 'Could not create a calibration workspace.'
: > "$scratch/trials.jsonl"
probes=0
smart_cancelled(){ [ ! -e "$cancel" ] || smart_fail 'Smart Tune was cancelled. Previous SQM settings were restored.'; }
smart_probe(){
    smart_cancelled
    probes=$((probes+1));[ "$probes" -le 6 ] || return 1
    smart_write running "$1" "$2"
    jq -n --arg dev "$dev" '{device:$dev}' > "$QM_RUN/sqm-test-request.json" || return 1
    QMI_SQM_INTERNAL=smart QMI_SQM_CONFIG_FILE="$scratch/candidate.json" /bin/sh "${QMI_SQM_PROBE_BIN:-$QM_ROOT/sqm-test.sh}" &
    child=$!;wait "$child";rc=$?;child=''
    smart_cancelled
    [ "$rc" = 0 ] && jq -e '.status=="complete" and .grade!=null' "$QM_RUN/sqm-test.json" >/dev/null || return 1
    cp "$QM_RUN/sqm-test.json" "$scratch/latest.json"
}
smart_trial(){
    jq -n --slurpfile config "$scratch/candidate.json" --slurpfile result "$scratch/latest.json" '{config:$config[0],result:$result[0]}' | jq -c . >> "$scratch/trials.jsonl"
}
if [ "$was_active" = true ];then
    printf '%s\n' "$original" > "$scratch/candidate.json"
    smart_probe current 'Checking the current profile before changing limits.' || smart_fail 'The current-profile test did not complete. Previous settings were retained.'
    smart_trial
    cp "$scratch/latest.json" "$scratch/original-result.json"
fi
changed=true
sqm_stop || smart_fail 'Owned SQM queues could not be removed safely.'
printf '%s' "$original" | jq --arg dev "$dev" '.device=$dev|.enabled=false' > "$scratch/candidate.json"
smart_probe capacity 'Measuring unshaped capacity and idle/loaded latency.' || smart_fail 'Capacity measurement failed or was too brief. Previous settings were restored.'
cp "$scratch/latest.json" "$scratch/baseline.json"
up_cap=$(jq '[2500000,([100,(.upload.mbps*1000|floor)]|max)]|min' "$scratch/baseline.json")
down_cap=$(jq '[2500000,([100,(.download.mbps*1000|floor)]|max)]|min' "$scratch/baseline.json")
prev=null;result=null
while [ "$probes" -lt 4 ];do
    rates=$(sqm_smart_rates "$up_cap" "$down_cap" "$prev" "$result") || smart_fail 'Could not calculate trial limits.'
    if [ "$prev" != null ] && [ "$rates" = "$prev" ];then break;fi
    printf '%s' "$original" | jq --arg dev "$dev" --argjson rates "$rates" '.enabled=true|.device=$dev|.upload_kbps=$rates.upload_kbps|.download_kbps=$rates.download_kbps' > "$scratch/candidate.json"
    sqm_stop && sqm_attach "$dev" "$(printf '%s' "$rates" | jq -r .upload_kbps)" "$(printf '%s' "$rates" | jq -r .download_kbps)" || smart_fail 'A trial could not attach safely. Previous settings were restored.'
    smart_probe trial 'Testing automatic rate limits; aiming for A+ without discarding speed unnecessarily.' || smart_fail 'A trial test failed. No unverified profile was saved; previous settings were restored.'
    smart_trial
    prev=$rates;result=$(cat "$scratch/latest.json")
done
while [ "$probes" -lt 6 ];do
    best=$(sqm_smart_select "$up_cap" "$down_cap" "$scratch/trials.jsonl")
    [ -n "$best" ] || smart_fail 'No valid profile was measured. Previous settings were restored.'
    printf '%s' "$best" | jq .config > "$scratch/candidate.json"
    sqm_stop && sqm_attach "$dev" "$(jq -r .upload_kbps "$scratch/candidate.json")" "$(jq -r .download_kbps "$scratch/candidate.json")" || smart_fail 'The selected profile could not attach. Previous settings were restored.'
    smart_probe verify 'Repeating the selected profile; using the worse repeated grade to avoid a lucky result.' || smart_fail 'Final verification failed. Previous settings were restored.'
    smart_trial
    ranked=$(sqm_smart_select "$up_cap" "$down_cap" "$scratch/trials.jsonl")
    if printf '%s' "$ranked" | jq -e --slurpfile candidate "$scratch/candidate.json" '.samples>=2 and .config.device==$candidate[0].device and .config.upload_kbps==$candidate[0].upload_kbps and .config.download_kbps==$candidate[0].download_kbps' >/dev/null;then break;fi
 done
best=$(sqm_smart_select "$up_cap" "$down_cap" "$scratch/trials.jsonl" 2)
[ -n "$best" ] || smart_fail 'No profile could be verified twice. Previous settings were restored.'
if [ "$was_active" = true ] && ! printf '%s' "$best" | jq -e --slurpfile original "$scratch/original-result.json" '
  ["A+","A","B","C","D","F"] as $grades|.rank<=([1,($grades|index($original[0].grade))]|max)' >/dev/null;then
    smart_fail 'Repeated grades were worse than the original profile. Previous settings were restored.'
fi
printf '%s' "$best" | jq .config > "$scratch/candidate.json"
printf '%s' "$best" | jq .result > "$scratch/latest.json"
sqm_stop && sqm_attach "$dev" "$(jq -r .upload_kbps "$scratch/candidate.json")" "$(jq -r .download_kbps "$scratch/candidate.json")" || smart_fail 'The verified profile could not attach. Previous settings were restored.'
smart_cancelled
jq --argjson at "$(date +%s)" '.mode="smart"|.tuned_at=$at' "$scratch/candidate.json" > "$sqm_config.new" && mv "$sqm_config.new" "$sqm_config" || smart_fail 'Could not save verified settings.'
command=$(jq -cn --arg root "$QM_ROOT" '["/bin/sh",$root+"/sqm-worker.sh"]')
net_spawn qmi-sqm "$command" || smart_fail 'The reconnect monitor did not start. Previous settings were restored.'
jq -n --argjson config "$(sqm_read_config)" --argjson probes "$probes" --slurpfile baseline "$scratch/baseline.json" --slurpfile verified "$scratch/latest.json" --slurpfile trials "$scratch/trials.jsonl" \
  '{status:"complete",message:"Smart Tune saved the selected profile. The grade is the worse repeated measurement for this profile; conditions can change. Re-tune when needed.",config:$config,probes:$probes,baseline:$baseline[0],verified:$verified[0],trials:$trials}' > "$state.new" && mv "$state.new" "$state" || smart_fail 'Could not save the tuning report.'
cp "$state" "$QM_ROOT/state/sqm-smart-result.json" || smart_fail 'Could not preserve the tuning report.'
cp "$scratch/baseline.json" "$QM_RUN/sqm-test-before.json"
cp "$scratch/latest.json" "$QM_RUN/sqm-test-after.json"
committed=true;finished=true
