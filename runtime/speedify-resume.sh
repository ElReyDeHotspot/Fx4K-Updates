#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/speedify-native.sh"
exec 8>"$QM_RUN/deploy.lock";sp_lock 8 || exit 1
exec 7>"$QM_RUN/network-write.lock";sp_lock 7 || exit 1
sp_start
