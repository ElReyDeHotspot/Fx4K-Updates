#!/bin/sh
# Boot retries run outside the dispatcher so other services can initialize.
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/network.sh"
. "$QM_ROOT/zerotier-native.sh"
native_identity_guard || exit 1
exec 6>"$QM_RUN/zerotier-startup.lock";flock -n 6 || exit 0
zt_boot_enabled || exit 0
zt_boot_write waiting 'Waiting for the router to finish initializing ZeroTier.'
n=0
while [ "$n" -lt 60 ];do
    zt_boot_enabled || { zt_boot_write cancelled 'Automatic startup was disabled.';exit 0; }
    (
        exec 9>"$QM_RUN/zerotier.lock";flock -n 9 || exit 75
        exec 8>"$QM_RUN/deploy.lock";flock -n 8 || exit 75
        exec 7>"$QM_RUN/network-write.lock";flock -n 7 || exit 75
        zt_boot_enabled || exit 76
        zt_start
    )
    result=$?
    if [ "$result" = 0 ];then zt_boot_write complete 'ZeroTier started automatically.';exit 0;fi
    [ "$result" != 76 ] || { zt_boot_write cancelled 'Automatic startup was disabled.';exit 0; }
    n=$((n+1));[ "$n" -ge 60 ] || sleep 2
done
zt_boot_write failed 'ZeroTier automatic startup did not complete. The Start on boot setting is retained; try Start ZeroTier.'
exit 1
