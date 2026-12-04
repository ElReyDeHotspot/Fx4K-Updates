#!/bin/sh
# Called through stdin only; never put a session cookie in argv or logs.
IFS= read -r token || exit 1
case "$token" in ''|*[!0-9a-f]*) exit 1;;esac
[ "${#token}" = 64 ] || exit 1
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_auth.sh"
is_setup_required && exit 1
qm_validate_session "$token" >/dev/null 2>&1
