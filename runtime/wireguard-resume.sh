#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/network.sh"
. "$QM_ROOT/dns-native.sh"
. "$QM_ROOT/wireguard-native.sh"
native_identity_guard && wg_capable && wg_installed || exit 0
attempt=0
while [ "$attempt" -lt 12 ];do
 attempt=$((attempt+1));sleep 5
 if (
  exec 8>"$QM_RUN/deploy.lock";flock -n 8 || exit 1
  exec 7>"$QM_RUN/network-write.lock";flock -n 7 || exit 1
  failed=false
  for slot in 1 2 3 4 5 6 7 8;do
   [ ! -s "$QM_RUN/wireguard-cancel-resume-$slot" ] || continue
   [ ! -s "$QM_RUN/wireguard-resumed-$slot" ] || continue
   if { [ "${1:-}" = boot ] && wg_read "$slot"|jq -e '.boot==true' >/dev/null; } || [ -s "$QM_RUN/wireguard-wanted-$slot" ];then
    if wg_start "$slot" >/dev/null 2>&1;then printf '1\n' > "$QM_RUN/wireguard-resumed-$slot";else failed=true;fi
   fi
  done
  [ "$failed" = false ]
 );then exit 0;fi
done
wg_write failed 'A saved VPN could not resume after retries. Check the optional installation, settings and network.'
