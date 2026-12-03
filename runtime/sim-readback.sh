#!/bin/sh
# Fresh modem readback, independent of the web SIM-manager cache.
sim_modem_slot() {
    local target raw
    target=$1
    case "$target" in 1|2) ;; *) return 1;; esac
    raw=$(printf '%s\n' "$target" | modem2_cli sim_mgr_get_slot_info 2>/dev/null) || return 1
    printf '%s\n' "$raw" | grep -q 'returned 0 ' || return 1
    printf '%s\n' "$raw" | awk '
      /^(card_state|sim_status|sim_state|wwan_state):/ {
        k=$0;sub(/:.*/,"",k);v=$0;sub(/^[^:]*: */,"",v);sub(/:.*/,"",v);gsub(/[^0-9]/,"",v);
        if(v!="")printf "%s\t%s\n",k,v;
      }' | jq -Rne --argjson slot "$target" '
        (reduce inputs as $line ({};($line|split("\t")) as $p|.[$p[0]]=($p[1]|tonumber))) as $v |
        select($v.card_state!=null and $v.sim_status!=null and $v.sim_state!=null and $v.wwan_state!=null) |
        {slot:$slot,present:($v.card_state==2),ready:($v.card_state==2 and $v.sim_state==3),
         active:($v.sim_status==1),connected:($v.wwan_state==5)}'
}
sim_modem_readback() {
    local raw active one two
    raw=$(modem2_cli sim_mgr_get_active_slot </dev/null 2>/dev/null) || return 1
    printf '%s\n' "$raw" | grep -q 'returned 0 ' || return 1
    active=$(printf '%s\n' "$raw" | sed -n 's/^Active Slot: *\[\([12]\)\].*/\1/p')
    case "$active" in 1|2) ;; *) return 1;; esac
    one=$(sim_modem_slot 1) && two=$(sim_modem_slot 2) || return 1
    jq -cen --argjson active "$active" --argjson one "$one" --argjson two "$two" '
      [$one,$two] as $slots | select(any($slots[];.slot==$active and .present and .ready and .active)) |
      {active_slot:$active,slots:$slots}'
}
sim_uim_readback() (
    local endpoint query tmp node port
    endpoint=$(qrtr-lookup 11 2>/dev/null | awk '$1==11 && $3==0{print $4,$5;exit}')
    set -- $endpoint; [ "$#" -eq 2 ] || exit 1
    node=$1;port=$2
    tmp=$(mktemp -d "$QM_RUN/uim-read.XXXXXX") || exit 1
    trap 'rm -f "$tmp/slots.json" "$tmp/mapping.json"; rmdir "$tmp" 2>/dev/null || true' EXIT
    for query in slots mapping; do
        if ! "$QM_ROOT/bin/qmi-read" "uim-$query" "$node" "$port" > "$tmp/$query.json"; then
            [ "$query" = mapping ] || exit 1
            printf '%s\n' '{"success":false,"tlvs":[]}' > "$tmp/mapping.json"
        fi
    done
    jq -n --slurpfile slots "$tmp/slots.json" --slurpfile mapping "$tmp/mapping.json" -f "$QM_ROOT/uim-slots-decode.jq"
)
