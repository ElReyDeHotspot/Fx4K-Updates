#!/bin/sh
. /data/qmanager-inseego/native.sh
sp_base=/data/qmi-speedify
version=$(jq -er '.version' "$QM_ROOT/speedify.json") || exit 1
case "$version" in ''|*[!0-9.-]*) exit 1;;esac
p=$sp_base/$version/usr/share/speedify
[ ! -L "$sp_base" ] && [ "$(cat "$sp_base/QMI-SPEEDIFY-1" 2>/dev/null)" = 1 ] || exit 1
unset LD_LIBRARY_PATH LD_PRELOAD
case "${1:-}" in
daemon) exec "$p/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1" --library-path "$p/lib/aarch64-linux-gnu" "$p/speedify" -d "$sp_base/config" -r "$p" -g "$QM_RUN/speedify-logs" -k "$sp_base/keys";;
cli) shift;exec "$p/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1" --library-path "$p/lib/aarch64-linux-gnu" "$p/speedify_cli" "$@";;
*) exit 2;;
esac
