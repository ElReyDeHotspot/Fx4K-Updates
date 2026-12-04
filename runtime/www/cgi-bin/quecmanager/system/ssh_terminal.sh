#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/ssh-web-native.sh"
cgi_headers
case "${REQUEST_METHOD:-}" in GET) sshgw_status;; *) cgi_method_not_allowed;;esac
