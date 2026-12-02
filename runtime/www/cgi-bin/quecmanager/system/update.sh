#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/fx4k-update-native.sh"
cgi_headers
cgi_handle_options
if [ "${REQUEST_METHOD:-}" = GET ]; then
    fx4k_status | jq '.+{managed_by:"opkg",package_name:"qmanager-inseego",latest_version:(.published_version//null),changelog:null,current_changelog:null,download_url:null,download_size:null,available_versions:[],download_state:null,include_prerelease:false,auto_update_enabled:false,auto_update_time:"",check_error:null}'
else
    cgi_error invalid_action 'Use the CustomGUI update buttons.'
fi
