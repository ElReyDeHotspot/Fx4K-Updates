#!/bin/sh
# Only the authenticated private gateway invokes these fixed actions.
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/speedify-native.sh"
native_identity_guard && sp_installed && sp_running || exit 1
exec 9>"$QM_RUN/speedify-action.lock";sp_lock 9 || exit 1
exec 8>"$QM_RUN/deploy.lock";sp_lock 8 || exit 1
exec 7>"$QM_RUN/network-write.lock";sp_lock 7 || exit 1
boot=$(jq -r '.boot_enabled//false' "$sp_config") || exit 1
case "${1:-}" in
connect)
    state=$(sp_cli state | jq -er .state) || exit 1
    [ "$state" != LOGGED_OUT ] || exit 1
    sp_cli pep off >/dev/null && sp_cli transport udp >/dev/null && sp_cli route default on >/dev/null || exit 1
    sp_save "$boot" true;;
disconnect) sp_save "$boot" false && sp_lan_off;;
*) exit 1;;
esac
