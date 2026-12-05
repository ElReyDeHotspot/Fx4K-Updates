#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/network.sh"
. "$QM_ROOT/dns-native.sh"
. "$QM_ROOT/wireguard-native.sh"
while :;do
 sleep 30
 (
  exec 8>"$QM_RUN/deploy.lock";flock -n 8 || exit 0
  exec 7>"$QM_RUN/network-write.lock";flock -n 7 || exit 0
  for slot in 1 2 3 4 5 6 7 8;do
   [ -s "$QM_RUN/wireguard-wanted-$slot" ] || continue
   if ! wg_start "$slot" >/dev/null 2>&1;then [ -s "$QM_RUN/wireguard-cancel-resume-$slot" ] || printf '1\n' > "$QM_RUN/wireguard-wanted-$slot";fi
  done
 )
done
