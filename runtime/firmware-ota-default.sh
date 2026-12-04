#!/bin/sh
# Retry initialization/lock contention outside the native runlevel dispatcher.
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/firmware-ota-native.sh"
ota_default_applied && exit 0
n=0
while [ "$n" -lt 6 ];do
    /bin/sh "$QM_ROOT/firmware-ota-worker.sh" default-off && exit 0
    n=$((n+1));[ "$n" -lt 6 ] || exit 1
    sleep 30
done
