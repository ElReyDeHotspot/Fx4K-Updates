#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/live-traffic-native.sh"
write(){ jq -n --arg phase "$1" --arg message "$2" --argjson at "$(date +%s)" '{phase:$phase,message:$message,updated_at:$at}' > "$QM_RUN/blocklist-job.new" && mv "$QM_RUN/blocklist-job.new" "$QM_RUN/blocklist-job.json"; }
exec 9>"$QM_RUN/blocklist-job.lock";n=0;until flock -n 9;do n=$((n+1));[ "$n" -lt 50 ] || exit 1;sleep 0.1;done
exec 8>"$QM_RUN/deploy.lock";flock -n 8 || { write failed 'A QManager update is running. Retry the block list shortly.';exit 1; }
exec 7>"$QM_RUN/network-write.lock";flock -n 7 || { write failed 'A network operation is running. Retry the block list shortly.';exit 1; }
config=$(lt_block_validate < "$QM_RUN/blocklist-pending.json") || { write failed 'Invalid block list.';exit 1; }
previous=$(lt_json "$lt_blocks" | lt_block_validate) || previous='{}';printf '%s' "$previous" | jq -e '.schema==1' >/dev/null || previous='{"schema":1,"enabled":false,"domains":[],"devices":[]}'
write running 'Applying website DNS and device Internet rules.'
if ! lt_block_apply "$config";then
    if lt_block_apply "$previous";then write failed 'Block list could not be applied; previous rules were restored.'
    else write failed 'Block-list recovery needs inspection. DNS or forwarding rules may be incomplete.';fi
    exit 1
fi
printf '%s\n' "$config" > "$lt_blocks.new" && chmod 600 "$lt_blocks.new" && mv "$lt_blocks.new" "$lt_blocks" || { lt_block_apply "$previous";write failed 'Could not save the block list.';exit 1; }
# Retire only affected clients’ existing flows so acceleration cannot keep a
# previously established connection alive. No global conntrack flush is used.
if printf '%s' "$config" | jq -e '.enabled==true' >/dev/null;then
    neighbors=$(ip -j neigh show dev br-lan)
    for mac in $(printf '%s' "$config" | jq -r '.devices[].mac');do
        for address in $(printf '%s' "$neighbors" | jq -r --arg mac "$mac" '.[]|select((.lladdr//""|ascii_downcase)==$mac)|.dst');do
            case "$address" in *:*) family=ipv6;;*) family=ipv4;;esac
            conntrack -D -f "$family" -s "$address" >/dev/null 2>&1 || true
            conntrack -D -f "$family" -d "$address" >/dev/null 2>&1 || true
        done
    done
fi
lt_block_monitor
sync
write complete 'Block list applied. Website rules use router DNS; device rules block forwarded Internet access and keep router management available.'
