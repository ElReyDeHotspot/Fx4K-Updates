#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/sqm-native.sh"
while sqm_read_config | jq -e '.enabled==true' >/dev/null;do
    (
        exec 8>"$QM_RUN/deploy.lock";flock -n 8 || exit 0
        exec 7>"$QM_RUN/network-write.lock";flock -n 7 || exit 0
        sqm_reconcile >/dev/null 2>&1 || true
    )
    sleep 5
done
