#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/opkg-maintenance-native.sh"
native_identity_guard || exit 1
[ "$(. /etc/openwrt_release;printf '%s %s' "$DISTRIB_RELEASE" "$DISTRIB_ARCH")" = '23.05.4 aarch64_cortex-a53' ] || exit 1
exec 9>"$QM_RUN/opkg-maintenance.lock";flock -n 9 || exit 0
exec 8>"$QM_RUN/deploy.lock"
n=0;until flock -n 8;do n=$((n+1));[ "$n" -lt 1200 ] || exit 1;sleep 0.1;done
pm_repair || { echo 'Package-feed repair needs inspection; no package installation attempted.' >&2;exit 1; }
pm_speedtest || { echo 'speedtest shortcut unavailable or already owned by another tool; left untouched.' >&2;exit 1; }
