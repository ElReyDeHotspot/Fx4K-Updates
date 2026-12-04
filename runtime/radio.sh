#!/bin/sh
# Private read-only Qualcomm NAS provider. Never changes RAT, bands or logging.
. "${QM_ROOT:-/data/qmanager-inseego}/native.sh"
native_thermals() {
    for directory in /sys/class/thermal/thermal_zone*; do
        read -r kind < "$directory/type" || continue
        read -r value < "$directory/temp" || continue
        case "$kind" in ''|zeroc|*[!a-zA-Z0-9._-]*) continue;; esac
        case "$value" in ''|*[!0-9-]*) continue;; esac
        [ "$value" -ge -20000 ] && [ "$value" -le 150000 ] || continue
        printf '%s\t%s\n' "$kind" "$value"
    done | jq -Rn '[inputs|split("\t")|{name:.[0],celsius:((.[1]|tonumber)/1000)}]'
}
native_radio_snapshot() {
    local endpoint node port query result thermals vendor config previous identity cache now mono boot active_slot modem_identity
    active_slot=${1:-null};modem_identity=${2:-}
    [ -x "$QM_ROOT/bin/qmi-read" ] || return 1
    [ "$(sha256sum "$QM_ROOT/bin/qmi-read" | cut -d' ' -f1)" = "$(jq -r .sha256 "$QM_ROOT/qmi-read.json")" ] || return 1
    endpoint=$(qrtr-lookup 3 2>/dev/null | awk '$1==3 && $3==0{print $4,$5;exit}')
    set -- $endpoint; [ "$#" -eq 2 ] || return 1
    node=$1; port=$2
    # Each observer lives at most 60s. Its private flock admits only one client.
    if [ -x "$QM_ROOT/bin/nr-bwp-watch" ]; then
        # Do not retain poller.lock or deployment/network locks in this child.
        nohup "$QM_ROOT/bin/nr-bwp-watch" "$node" "$port" "$QM_RUN/nr-bwp.json" 7>&- 8>&- 9>&- </dev/null >/dev/null 2>&1 &
    fi
    for query in rf cell signal ca arfcn nr-ca; do
        if ! "$QM_ROOT/bin/qmi-read" "$query" "$node" "$port" > "$QM_RUN/nas-$query.new" 2> "$QM_RUN/nas-$query.error"; then
            printf '%s\n' '{"success":false,"tlvs":[]}' > "$QM_RUN/nas-$query.new"
        fi
        mv "$QM_RUN/nas-$query.new" "$QM_RUN/nas-$query.json"
    done
    thermals=$(native_thermals)
    result=$(jq -n --slurpfile rf "$QM_RUN/nas-rf.json" --slurpfile cell "$QM_RUN/nas-cell.json" --slurpfile signal "$QM_RUN/nas-signal.json" \
        --slurpfile ca "$QM_RUN/nas-ca.json" --slurpfile arfcn "$QM_RUN/nas-arfcn.json" --slurpfile nr_ca "$QM_RUN/nas-nr-ca.json" --slurpfile enums "$QM_ROOT/nas-enums.json" --argjson now "$(date +%s)" --argjson thermals "$thermals" \
        -f "$QM_ROOT/nas-decode.jq") || return 1
    config=$(jq -ce 'select(type=="object" and (.timestamp|type)=="number" and (.cells|type)=="array")' "$QM_RUN/nr-bwp.json" 2>/dev/null) || config=null
    previous=$(jq -ce 'select(.schema==1)' "$QM_RUN/nr-bwp-context.json" 2>/dev/null) || previous=null
    identity=$modem_identity;[ -n "$identity" ] || identity='{}'
    identity=$(printf '%s' "$identity" | jq -c --argjson slot "$active_slot" '{slot:$slot,iccid:(.iccid//"")}') || identity=null
    now=$(date +%s);mono=$(cut -d. -f1 /proc/uptime);boot=$(cat /proc/sys/kernel/random/boot_id)
    # Keep the original report timestamp. Only uninterrupted, identity-matching
    # live polls can retain an older configuration; a new session needs a report.
    cache=$(printf '%s' "$result" | jq --argjson config "$config" --argjson previous "$previous" \
      --argjson identity "$identity" --argjson now "$now" --argjson mono "$mono" --arg boot "$boot" \
      -f "$QM_ROOT/nr-bwp-cache.jq") || cache='{"effective":null}'
    if printf '%s' "$cache" > "$QM_RUN/nr-bwp-context.new" && mv "$QM_RUN/nr-bwp-context.new" "$QM_RUN/nr-bwp-context.json";then
        config=$(printf '%s' "$cache" | jq -c '.effective') || config=null
    else config=null;fi
    # Missing or invalid configuration cannot erase current serving frequencies.
    result=$(printf '%s' "$result" | jq --argjson config "$config" --argjson now "$(date +%s)" \
        --slurpfile enums "$QM_ROOT/nas-enums.json" -f "$QM_ROOT/nr-bwp-merge.jq") || return 1
    vendor='[]'
    if printf '%s' "$result" | jq -e '.rf|any(.[];.technology=="LTE")' >/dev/null; then
        vendor=$(native_vendor_ca || echo '[]')
    fi
    printf '%s' "$result" | jq --argjson vendor "$vendor" '.+{vendor_ca:$vendor}'
}
native_vendor_ca() {
    local raw
    raw=$(modem2_cli get_ca_band_list </dev/null 2>/dev/null) || return 1
    printf '%s\n' "$raw" | grep -q 'returned 0 ' || return 1
    printf '%s\n' "$raw" | awk '/^ca_bands\[[0-9]+\] - / {
        index_value=$0;sub(/^ca_bands\[/,"",index_value);sub(/\].*/,"",index_value)
        key=$0;sub(/^.* - /,"",key);sub(/:\[.*/,"",key)
        value=$0;sub(/^.*:\[/,"",value);sub(/\].*/,"",value)
        if(value ~ /^-?[0-9]+$/) printf "%s\t%s\t%s\n",index_value,key,value
    }' | jq -Rn 'reduce inputs as $line ({};($line|split("\t")) as $p|.[$p[0]][$p[1]]=($p[2]|tonumber))|to_entries|sort_by(.key|tonumber)|map(.value)'
}
