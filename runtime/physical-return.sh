#!/bin/sh
. "$QM_ROOT/sim-readback.sh"
physical_gpio=${QM_PHYSICAL_GPIO:-/sys/class/gpio/gpio462/value}
physical_manual_ready() {
    local mode boot
    mode=$(ubus -t 10 call sysinterface.sim get_switch_mode '{}') || return 1
    boot=$(ubus -t 10 call insg_bootOne getAutoSelectSimFlag '{}') || return 1
    printf '%s' "$mode" | jq -e '.mode==0' >/dev/null &&
        printf '%s' "$boot" | jq -e '.statusCode==201 and .autoSelectSimFlag==0' >/dev/null
}
physical_command() {
    local rc
    esim_run 25 "$@"; rc=$?
    # Idempotent commands may return NO_EFFECT. Postconditions are checked below.
    if grep -q 'QMI_ERR_NO_EFFECT' "$QM_RUN/esim-output"; then return 0; fi
    [ "$rc" = 0 ] && ! grep -Eq 'Error:|failed' "$QM_RUN/esim-output"
}
physical_map() { printf '1\n%s\n' "$1" | nwcli qmi_idl switch_slot; }
physical_verified() {
    local state card
    state=$(sim_uim_readback) || return 1
    printf '%s' "$state" | jq -e --argjson target "$1" '
      .mapping[0]==$target and any(.slots[];.slot==$target and .present and .active and (.is_euicc|not))' >/dev/null || return 1
    card=$(sim_modem_slot "$1") || return 1
    printf '%s' "$card" | jq -e '.present and .ready and .active' >/dev/null
}
physical_write_receipt() {
    jq -n --argjson slot "$1" --argjson at "$(date +%s)" '{mode:"physical",slot:$slot,verified:true,read_at:$at}' > "$QM_RUN/sim-route.json.new" && mv "$QM_RUN/sim-route.json.new" "$QM_RUN/sim-route.json"
}
physical_restore() {
    local n state card
    physical_command nwcli qmi_idl uim_power_down || true
    [ ! -e "$physical_gpio" ] || printf '%s\n' "$physical_old_route" > "$physical_gpio" || return 1
    physical_command physical_map "$physical_old_slot" || return 1
    if [ "$physical_old_route" = 1 ] && [ "$physical_old_slot" = 2 ]; then
        physical_command nwcli qmi_idl uim_power_up_esim || return 1
    else physical_command nwcli qmi_idl uim_power_up || return 1; fi
    n=0
    while [ "$n" -lt 15 ]; do
        if [ "$physical_old_route" = 0 ]; then physical_verified "$physical_old_slot" && return 0
        else
            state=$(sim_uim_readback) || state=null
            card=$(sim_modem_slot "$physical_old_slot") || card=null
            printf '%s' "$state" | jq -e --argjson slot "$physical_old_slot" '.mapping[0]==$slot' >/dev/null &&
                printf '%s' "$card" | jq -e '.present and .ready and .active' >/dev/null && return 0
        fi
        n=$((n+1));sleep 2
    done
    return 1
}
physical_return() {
    local target state n ok
    target=$1
    case "$target" in 1|2) ;; *) message='Choose physical Slot1 or Slot2.';return 1;; esac
    physical_manual_ready || { message='Choose manual SIM selection before returning to a physical slot. No routing change was made.';return 1; }
    state=$(sim_uim_readback) || { message='Could not read modem physical routing. No routing change was made.';return 1; }
    physical_old_slot=$(printf '%s' "$state" | jq -er '.mapping[0]|select(.==1 or .==2)') || return 1
    if [ -e "$physical_gpio" ]; then physical_old_route=$(cat "$physical_gpio")
    elif printf '%s' "$state" | jq -e 'all(.slots[];.is_euicc==false)' >/dev/null; then physical_old_route=0
    else message='The physical/eSIM routing control is unavailable. No change was made.';return 1; fi
    case "$physical_old_route" in 0|1) ;; *) message='Could not read the previous route. No change was made.';return 1;; esac
    if [ "$physical_old_route" = 0 ] && physical_verified "$target"; then
        physical_write_receipt "$target" || return 1
        message="Physical Slot$target is already selected and ready. Neither slot is locked.";return 0
    fi
    if [ "$physical_old_route" = 0 ] && ! printf '%s' "$state" | jq -e --argjson target "$target" 'any(.slots[];.slot==$target and .present and (.is_euicc|not))' >/dev/null; then
        message="No physical SIM is detected in Slot$target. The current slot was left unchanged.";return 1
    fi
    esim_write running return_physical "Returning to physical Slot$target: reinitializing SIM routing."
    physical_pending_restore=true
    ok=false
    if physical_command nwcli qmi_idl uim_power_down &&
       { [ ! -e "$physical_gpio" ] || { printf '0\n' > "$physical_gpio" && [ "$(cat "$physical_gpio")" = 0 ]; }; } &&
       physical_command physical_map "$target"; then
        state=$(sim_uim_readback) || state=null
        if printf '%s' "$state" | jq -e --argjson target "$target" '.mapping[0]==$target' >/dev/null && physical_command nwcli qmi_idl uim_power_up; then
            n=0
            while [ "$n" -lt 20 ]; do
                if physical_verified "$target"; then ok=true;break;fi
                n=$((n+1));esim_write running return_physical "Waiting for physical Slot$target to become ready ($n/20).";sleep 2
            done
        fi
    fi
    if [ "$ok" = true ]; then
        physical_pending_restore=false
        physical_write_receipt "$target" || return 1
        rm -f "$esim_info" "$QM_RUN/esim-modem.json"
        esim_guide_write idle || return 1
        message="Physical Slot$target is selected and ready. Cellular service may take longer to reconnect. Neither physical slot is locked."
        return 0
    fi
    if physical_restore; then message="Physical Slot$target could not be verified. The previous route was restored."
    else message="Physical Slot$target could not be verified, and restoration is unconfirmed. Check SIM status before retrying.";fi
    physical_pending_restore=false
    return 1
}
