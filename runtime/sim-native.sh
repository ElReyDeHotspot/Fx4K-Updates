#!/bin/sh
# Use the same SIM-manager methods as the stock Inseego interface.
[ ! -f "${QM_ROOT:-/data/qmanager-inseego}/sim-readback.sh" ] || . "${QM_ROOT:-/data/qmanager-inseego}/sim-readback.sh"
sim_rpc() { ubus -t 10 call "$1" "$2" "$3"; }
sim_native_policy() {
    local slots slot imsi method raw
    slots=$(sim_rpc sysinterface.sim.slot get_all_slots_info '{}') || return 1
    for slot in 1 2; do
        imsi=$(printf '%s' "$slots" | jq -er --argjson slot "$slot" '.slots_info[]|select(.slot==$slot and .card_state==2)|.imsi|select(type=="string" and length>=5 and length<=16)') || continue
        case "$imsi" in ''|*[!0-9]*) continue;; esac
        for method in get_auto_algo_configs get_priority_SIM_configs get_sig_qlty_configs; do
            raw=$(printf '%s\n' "$imsi" | sim_mgr_cli "$method" 2>/dev/null) || continue
            printf '%s\n' "$raw" | grep -q 'returned 0 ' || continue
            printf '%s\n' "$raw" | awk -v slot="$slot" '/: *\[-?[0-9]+\] *$/ {
                key=$0;sub(/:.*/,"",key);gsub(/^ +| +$/,"",key)
                value=$0;sub(/^.*\[/,"",value);sub(/\].*/,"",value)
                printf "%s\t%s\t%s\n",slot,key,value
            }'
        done
    done | jq -Rn '{success:true,slots:(reduce inputs as $line ({};($line|split("\t")) as $p|.[$p[0]][$p[1]]=($p[2]|tonumber))|to_entries|map(.value+{slot:(.key|tonumber)}))}'
}
sim_native_status() {
    local slots active priority mode switching boot config value actual
    slots=$(sim_rpc sysinterface.sim.slot get_all_slots_info '{}') || return 1
    active=$(sim_rpc sysinterface.sim get_active_slot '{}') || return 1
    priority=$(sim_rpc sysinterface.sim get_priority_sim '{}') || return 1
    mode=$(sim_rpc sysinterface.sim get_switch_mode '{}') || return 1
    switching=$(sim_rpc sysinterface.sim get_switch_status '{}') || return 1
    boot=$(sim_rpc insg_bootOne getAutoSelectSimFlag '{}') || boot='{}'
    config=$(sim_rpc insg_bootOne getAutoSelectSimConfig '{}') || config='{}'
    value=$(jq -cen --argjson slots "$slots" --argjson active "$active" --argjson priority "$priority" --argjson mode "$mode" --argjson switching "$switching" --argjson boot "$boot" --argjson config "$config" --argjson now "$(date +%s)" '
      select(($slots.slots_info|type)=="array" and ($mode.mode==0 or $mode.mode==1) and ($active.slot==0 or $active.slot==1 or $active.slot==2) and ($switching.sim_switch_status|type)=="number") |
      {success:true,read_at:$now,active_slot:(if $active.slot==0 then null else $active.slot end),auto_switch:($mode.mode==1),
       boot_auto_select:(if $boot.statusCode==201 and ($boot.autoSelectSimFlag==0 or $boot.autoSelectSimFlag==1) then $boot.autoSelectSimFlag==1 else null end),
       boot_next_start:($boot.runNextBoot==1),
       selection_mode:(if $boot.autoSelectSimFlag==1 then "auto_select" elif $mode.mode==1 then "auto_switch" else "manual" end),
       boot_config:(if $config.statusCode==201 then $config|del(.statusCode,.message) else null end),
       switch_status:$switching.sim_switch_status,switching:($switching.sim_switch_status==1),
       slots:[$slots.slots_info[]|select(.slot==1 or .slot==2)|{slot,present:(.card_state==2),selectable:(.card_state==2),ready:(.card_state==2 and .sim_state==7),
         active:(.slot==$active.slot and .sim_status==1),preferred:(.imsi!="" and .imsi!=null and .imsi==$priority.imsi),
         carrier:(.oper_name//""|rtrimstr(" ")),connected:(.conn_status==2),
         iccid_suffix:(if (.iccid|type)=="string" and (.iccid|length)>=4 then .iccid[-4:] else null end)}]|sort_by(.slot)}') || return 1
    if printf '%s' "$value" | jq -e '.switching or .active_slot==null' >/dev/null && command -v sim_modem_readback >/dev/null; then
        if actual=$(sim_modem_readback); then
            printf '%s' "$value" | jq --argjson actual "$actual" '
              .active_slot=$actual.active_slot | .switching=false | .switch_status=3 |
              .state_source="modem-readback" | .readback_reconciled=true |
              .slots |= map(. as $old | ([$actual.slots[]|select(.slot==$old.slot)][0]) as $live |
                if $live!=null then .+$live+{selectable:$live.present,carrier:"",iccid_suffix:null} else . end)'
            return
        fi
    fi
    printf '%s\n' "$value"
}
sim_native_error() { jq -cn --arg code "$1" --arg message "$2" '{success:false,error:$code,detail:$message}'; }
sim_native_switch() {
    local target state imsi reply
    target=$1
    case "$target" in 1|2) ;; *) sim_native_error invalid_slot 'Choose SIM 1 or SIM 2.'; return;; esac
    state=$(sim_native_status) || { sim_native_error sim_unavailable 'Could not read SIM status. Refresh before trying again.'; return; }
    if printf '%s' "$state" | jq -e '.switching' >/dev/null; then sim_native_error sim_busy 'A SIM switch is already in progress.'; return; fi
    if ! printf '%s' "$state" | jq -e '.auto_switch==false and .boot_auto_select==false' >/dev/null; then sim_native_error automatic_selection 'Manual selection requires automatic SIM selection and switching to be off.'; return; fi
    if printf '%s' "$state" | jq -e --argjson slot "$target" '.active_slot==$slot' >/dev/null; then
        jq -cn --argjson slot "$target" '{success:true,requested_slot:$slot,already_active:true}'; return
    fi
    if ! printf '%s' "$state" | jq -e --argjson slot "$target" 'any(.slots[];.slot==$slot and .present)' >/dev/null; then sim_native_error sim_not_ready 'No SIM is detected in the selected slot.'; return; fi
    imsi=$(sim_rpc sysinterface.sim.slot get_all_slots_info '{}' | jq -er --argjson slot "$target" '[.slots_info[]|select(.slot==$slot and .card_state==2 and .sim_state==7)]|select(length==1)|.[0].imsi|select(type=="string" and length>=5 and length<=16)') || imsi=''
    case "$imsi" in ''|*[!0-9]*) imsi='';; esac
    if [ -n "$imsi" ]; then
        reply=$(sim_rpc sysinterface.sim set_active_sim "$(jq -cn --arg imsi "$imsi" '{imsi:$imsi}')") || { sim_native_error sim_uncertain 'The switch request did not return. Refresh status before retrying.'; return; }
    else
        # Inactive slots can report SIM_ERROR and no IMSI until selected.
        # The native slot operation initializes that card; it does not unlock it.
        reply=$(printf '%s\n' "$target" | modem2_cli sim_mgr_switch_slot 2>&1) || { sim_native_error sim_uncertain 'The slot switch did not return. Refresh status before retrying.'; return; }
        printf '%s\n' "$reply" | grep -q 'returned 0 ' || { sim_native_error sim_switch_failed 'The modem did not accept the slot switch.'; return; }
    fi
    jq -cn --argjson slot "$target" '{success:true,requested_slot:$slot,already_active:false}'
}
sim_native_mode() {
    local mode state actual previous restored
    mode=$1
    case "$mode" in manual|auto_select|auto_switch) ;; *) sim_native_error invalid_mode 'Choose a SIM selection mode.'; return;; esac
    state=$(sim_native_status) || { sim_native_error sim_unavailable 'Could not read SIM status.'; return; }
    if printf '%s' "$state" | jq -e '.switching' >/dev/null; then sim_native_error sim_busy 'Wait for the current SIM switch to finish.'; return; fi
    previous=$(printf '%s' "$state" | jq -r .selection_mode)
    if ! sim_mode_write "$mode"; then
        restored=false; sim_mode_write "$previous" && restored=true
        if [ "$restored" = true ]; then sim_native_error mode_unconfirmed 'The change was not confirmed. The previous mode was restored.'
        else sim_native_error mode_uncertain 'The change could not be confirmed. Refresh to check the current selection mode.'; fi
        return
    fi
    sim_native_status
}
sim_mode_write() {
    local flag mode reply state
    flag=0; mode=0
    case "$1" in auto_select) flag=1;; auto_switch) mode=1;; manual) ;; *) return 1;; esac
    # Disable the competing service first. Auto-Select is scheduled for startup.
    if [ "$flag" = 1 ]; then
        sim_rpc sysinterface.sim set_switch_mode '{"mode":0}' >/dev/null || return 1
        reply=$(sim_rpc insg_bootOne setAutoSelectSimFlag '{"autoSelectSimFlag":1,"runNextBoot":1}') || return 1
    else
        reply=$(sim_rpc insg_bootOne setAutoSelectSimFlag '{"autoSelectSimFlag":0,"runNextBoot":0}') || return 1
        printf '%s' "$reply" | jq -e '.statusCode==201 and .autoSelectSimFlag==0' >/dev/null || return 1
        sim_rpc sysinterface.sim set_switch_mode "$(jq -cn --argjson mode "$mode" '{mode:$mode}')" >/dev/null || return 1
    fi
    state=$(sim_native_status) || return 1
    printf '%s' "$state" | jq -e --arg expected "$1" '.selection_mode==$expected and (.auto_switch and .boot_auto_select|not)' >/dev/null
}
sim_native_boot_config() {
    local config before reply actual
    config=$1
    before=$(sim_rpc insg_bootOne getAutoSelectSimConfig '{}' | jq -ce 'select(.statusCode==201)|del(.statusCode,.message)') || { sim_native_error config_unavailable 'Could not read the current selection criteria.'; return; }
    reply=$(sim_rpc insg_bootOne setAutoSelectSimConfig "$config") || reply='{}'
    actual=$(sim_rpc insg_bootOne getAutoSelectSimConfig '{}' | jq -c 'del(.statusCode,.message)') || actual='{}'
    if ! printf '%s' "$actual" | jq -e --argjson expected "$config" '.==$expected' >/dev/null; then
        sim_rpc insg_bootOne setAutoSelectSimConfig "$before" >/dev/null || true
        sim_native_error config_unconfirmed 'The selection criteria were not confirmed. Refresh before trying again.'; return
    fi
    sim_native_status
}
