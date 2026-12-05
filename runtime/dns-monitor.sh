#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/dns-native.sh"
while [ -s "$nd_config" ] || [ -s "$QM_RUN/wireguard-dns.json" ];do
 (
  exec 8>"$QM_RUN/deploy.lock";flock -n 8 || exit 0
  exec 7>"$QM_RUN/network-write.lock";flock -n 7 || exit 0
  config=$(nd_saved) && nd_apply "$config"
 ) >/dev/null 2>&1
 sleep 30
done
