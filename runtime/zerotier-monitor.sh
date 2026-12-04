#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/network.sh"
. "$QM_ROOT/zerotier-native.sh"
exec 9>"$QM_RUN/zerotier-monitor.lock"
n=0;until flock -n 9;do n=$((n+1));[ "$n" -lt 60 ] || exit 0;sleep 0.1 9>&-;done
while zt_installed;do
    (exec 8>"$QM_RUN/deploy.lock";flock -n 8 || exit 0
     exec 7>"$QM_RUN/network-write.lock";flock -n 7 || exit 0
     if zt_running;then zt_refresh_access;else zt_clear_access;fi) >/dev/null 2>&1
    sleep 5 9>&-
done
