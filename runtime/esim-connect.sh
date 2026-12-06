#!/bin/sh
# Run under the eSIM worker's deployment/network locks.
esim_progress() { message=$1; esim_write running "$action" "$message"; }
esim_route_interface() {
    ip "-$1" route show table all 2>/dev/null | awk '$1=="default" {for(i=1;i<NF;i++) if($i=="dev" && $(i+1)~/^rmnet_data[0-9]+$/){print $(i+1);exit}}'
}
esim_interface_addresses() {
    [ -n "$2" ] || return 0
    ip "-$1" addr show "$2" 2>/dev/null | awk -v family="$1" 'family==4 && $1=="inet" {print $2} family==6 && $1=="inet6" && /scope global/ {print $2}'
}
esim_select_slot2() {
    local state reply n
    . "$QM_ROOT/sim-native.sh"
    state=$(sim_native_status) || { message='Could not read SIM selection. Refresh before trying again.'; return 1; }
    if ! printf '%s' "$state" | jq -e '.selection_mode=="manual"' >/dev/null; then
        esim_progress 'Selecting manual SIM control for eSIM.'
        reply=$(sim_native_mode manual) || return 1
        printf '%s' "$reply" | jq -e '.success==true' >/dev/null || { message='Could not confirm manual SIM control.'; return 1; }
    fi
    esim_progress 'Selecting Slot2 for eSIM.'
    reply=$(sim_native_switch 2) || return 1
    if ! printf '%s' "$reply" | jq -e '.success==true' >/dev/null; then
        message=$(printf '%s' "$reply" | jq -r '.detail//"Slot2 could not be selected. Refresh and retry."'); return 1
    fi
    for n in 1 2 3 4 5 6 7 8 9 10; do
        esim_progress 'Waiting for Slot2 to become active.'
        if esim_run 10 modem2_cli sim_mgr_get_active_slot && grep -Eq '^Active Slot: *\[2\]' "$QM_RUN/esim-output"; then return 0; fi
        sleep 2
    done
    message='Slot2 selection was requested but not confirmed. Refresh SIM status before retrying.'; return 1
}
esim_prepare() {
    local ready n gpio
    ready=false
    esim_progress 'Checking eUICC readiness.'
    if esim_read_info && jq -e '.isdr_direct_ready==true' "$esim_info" >/dev/null; then ready=true; fi
    if [ "$ready" != true ]; then
        gpio=$(cat /sys/class/gpio/gpio462/value 2>/dev/null || true)
        if [ "$gpio" != 1 ]; then
            esim_progress 'Turning on the eUICC.'
            # Do not cycle an already powered card or disable its active profile.
            esim_run 20 nwcli qmi_idl uim_enable_esim 1 || true
            sleep 2
        fi
    fi
    esim_select_slot2 || return 1
    for n in 1 2 3 4 5 6; do
        esim_progress 'Reading the eUICC and installed profiles.'
        if esim_read_info && jq -e '.isdr_direct_ready==true' "$esim_info" >/dev/null; then return 0; fi
        if [ "$n" = 1 ]; then esim_run 15 nwcli qmi_idl uim_power_up_esim || true; fi
        sleep 2
    done
    message='Slot2 is selected, but the eUICC is not ready. Use Enable eSIM — NV 67312 in Setup eSIM to verify access; a first-time unlock may require one reboot.'; return 1
}
esim_service_receipt() {
    jq -n --argjson id "$1" --arg v4 "$2" --arg v6 "$3" --arg i4 "$4" --arg i6 "$5" --argjson at "$(date +%s)" \
        '{profile_id:$id,slot:2,checked_at:$at,ipv4:$v4,ipv6:$v6,ipv4_interface:$i4,ipv6_interface:$i6,internet_verified:($v4=="passed" or $v6=="passed")}' > "$QM_RUN/esim-service.json.new" && mv "$QM_RUN/esim-service.json.new" "$QM_RUN/esim-service.json"
}
esim_check_family() (
    local family iface code source table pinned=false result=failed
    family=$1; iface=$2
    [ -n "$iface" ] && [ -n "$(esim_interface_addresses "$family" "$iface")" ] || { printf unavailable; return; }
    esim_progress "Checking IPv$family Internet over cellular." >&2
    source=$(esim_interface_addresses "$family" "$iface" | head -n 1 | cut -d/ -f1)
    table=$(ip "-$family" route show table all | awk -v dev="$iface" '$1=="default"{d="";t="";for(i=1;i<NF;i++){if($i=="dev")d=$(i+1);if($i=="table")t=$(i+1)}if(d==dev && t~/^[0-9]+$/){print t;exit}}')
    case "$source:$table" in *[!0-9a-fA-F.:]*|:*) ;; *)
        if [ -n "$table" ] && ip "-$family" rule add priority 99 from "$source" lookup "$table" 2>/dev/null;then pinned=true;trap 'ip "-$family" rule del priority 99 from "$source" lookup "$table" 2>/dev/null || true' EXIT;trap 'exit 1' HUP INT TERM;fi;;
    esac
    if esim_run 15 curl -q "-$family" --proto '=https' --interface "$iface" --noproxy '*' -fsS -o /dev/null --connect-timeout 5 --max-time 12 -w '%{http_code}' https://example.com/; then
        code=$(cat "$QM_RUN/esim-output")
        case "$code" in 2??|3??) result=passed;; esac
    fi
    [ "$pinned" != true ] || ip "-$family" rule del priority 99 from "$source" lookup "$table" 2>/dev/null
    trap - EXIT HUP INT TERM
    printf '%s' "$result"
)
esim_verify_service() {
    local target n i4 i6 v4 v6 expected actual identity_ready
    target=$1; i4=''; i6=''
    expected=$(jq -r --argjson id "$target" '.profiles[]?|select(.profile_id==$id)|.iccid//.iccid_suffix//""' "$esim_info")
    case "$expected" in ''|*[!0-9]*) message='The selected profile has no usable ICCID to verify modem identity. Refresh profiles before retrying.'; return 1;; esac
    [ "${#expected}" -ge 4 ] || { message='The reported profile ICCID is too short to verify modem identity.'; return 1; }
    identity_ready=false
    for n in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        esim_progress 'Waiting for cellular registration and an IP address.'
        i4=$(esim_route_interface 4); i6=$(esim_route_interface 6)
        actual=''
        if esim_run 10 modem2_cli get_info; then actual=$(sed -n 's/^iccid: *\[\([0-9]*\)\].*/\1/p' "$QM_RUN/esim-output"); fi
        case "$actual" in *"$expected") identity_ready=true;; *) identity_ready=false;; esac
        if [ "$identity_ready" = true ] && [ -n "$(esim_interface_addresses 4 "$i4")$(esim_interface_addresses 6 "$i6")" ]; then break; fi
        sleep 4
    done
    if [ "$identity_ready" != true ]; then
        esim_modem_snapshot || true
        message='The modem has not loaded the selected eSIM identity yet. Slot2 remains selected; use Check connection to retry.'; return 1
    fi
    # Recheck the card and selected slot, not just a possibly stale default route.
    esim_read_info && jq -e --argjson id "$target" '.active_profile_id==$id' "$esim_info" >/dev/null || { message='The selected eSIM profile is no longer active. Refresh before retrying.'; return 1; }
    esim_modem_snapshot || return 1
    jq -e '.active_slot==2' "$QM_RUN/esim-modem.json" >/dev/null || { message='The modem is no longer using Slot2. Refresh SIM status.'; return 1; }
    unset HTTP_PROXY HTTPS_PROXY http_proxy https_proxy ALL_PROXY all_proxy
    v4=$(esim_check_family 4 "$i4"); v6=$(esim_check_family 6 "$i6")
    esim_service_receipt "$target" "$v4" "$v6" "$i4" "$i6" || return 1
    if [ "$v4" != passed ] && [ "$v6" != passed ]; then
        message='eSIM is enabled on Slot2, but cellular Internet is not verified. Check coverage, mobile data and APN settings, then use Check connection to retry.'; return 1
    fi
    message="eSIM is in use on Slot2. Cellular Internet verified: IPv4 $v4; IPv6 $v6."
}
esim_use_profile() {
    local target
    target=$1
    rm -f "$QM_RUN/esim-service.json"
    esim_prepare || return 1
    jq -e --argjson id "$target" '[.profiles[]?|select(.profile_id==$id)]|length==1' "$esim_info" >/dev/null || { message='That profile is no longer installed. Refresh the profile list.'; return 1; }
    if ! jq -e --argjson id "$target" '.active_profile_id==$id' "$esim_info" >/dev/null; then
        esim_progress 'Enabling the selected eSIM profile.'
        esim_run 40 "$esim_agent" --esim-enable "$target" && esim_result_ok || { message='Could not enable the selected profile. Refresh profiles before retrying.'; return 1; }
        esim_read_info && jq -e --argjson id "$target" '.active_profile_id==$id' "$esim_info" >/dev/null || { message='The profile enable was not confirmed. Refresh profiles before retrying.'; return 1; }
    fi
    esim_verify_service "$target"
}
