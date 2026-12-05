#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/network.sh"
. "$QM_ROOT/dns-native.sh"
exec 9>"$QM_RUN/manual-dns-job.lock";flock -n 9 || exit 0
exec 8>"$QM_RUN/deploy.lock";n=0;until flock -n 8;do n=$((n+1));[ "$n" -lt 100 ] || { nd_write failed 'A QManager update is running. Retry shortly.';exit 1; };sleep 0.1;done
exec 7>"$QM_RUN/network-write.lock";n=0;until flock -n 7;do n=$((n+1));[ "$n" -lt 100 ] || { nd_write failed 'A network operation is running. Retry shortly.';exit 1; };sleep 0.1;done
native_identity_guard && nd_capable || exit 1
previous=$(nd_saved) || exit 1
if [ "${1:-}" = resume ];then config=$previous;else config=$(nd_json "$QM_RUN/manual-dns-pending.json"|nd_validate) || { nd_write failed 'Invalid DNS settings.';exit 1; };fi
nd_write applying 'Applying router and LAN DNS settings.'
if ! nd_apply "$config";then if nd_apply "$previous";then nd_write failed 'DNS change failed; previous settings were restored.';else nd_write failed 'DNS recovery needs inspection.';fi;exit 1;fi
if [ "${1:-}" != resume ];then printf '%s\n' "$config" > "$nd_config.new" && chmod 600 "$nd_config.new" && sync && mv "$nd_config.new" "$nd_config" && sync || { nd_apply "$previous";nd_write failed 'Could not save DNS settings.';exit 1; };fi
nd_monitor
nd_write complete 'DNS settings applied. Clients using encrypted DNS keep their own resolver.'
