#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/live-traffic-native.sh"
while jq -e '.enabled==true' "$lt_blocks" >/dev/null 2>&1;do
    (
        exec 8>"$QM_RUN/deploy.lock";flock -n 8 || exit 0
        exec 7>"$QM_RUN/network-write.lock";flock -n 7 || exit 0
        lt_block_resume
    ) >/dev/null 2>&1
    sleep 15
done
