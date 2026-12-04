#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/fx4k-update-native.sh"
while fx4k_auto_enabled;do
    fx4k_auto_once || true
    sleep 60
done
