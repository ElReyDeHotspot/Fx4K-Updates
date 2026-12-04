#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
. "$QM_ROOT/speedify-native.sh"
cgi_headers;cgi_handle_options
sp_reject(){ cgi_error speedify_request "$1";exit 0; }
case "${REQUEST_METHOD:-}" in
GET) sp_status;;
POST)
    cgi_read_post
    native_identity_guard || sp_reject 'WAN Bonding requires the supported FX4210 firmware.'
    action=$(printf '%s' "$POST_DATA" | jq -er '.action|select(.=="install" or .=="start" or .=="stop" or .=="activation" or .=="connect" or .=="disconnect" or .=="mode" or .=="priority" or .=="boot")') || sp_reject 'Choose a WAN Bonding action.'
    printf '%s' "$POST_DATA" | jq -e '.confirmed==true' >/dev/null || sp_reject 'Confirm the Speedify action.'
    exec 9>"$QM_RUN/speedify-action.lock";sp_lock 9 || sp_reject 'Another WAN Bonding operation is busy.'
    if [ "$action" = install ];then
        if sp_install_running;then sp_status;exit;fi
        spec=$(jq -cn --arg root "$QM_ROOT" '{name:"qmi-speedify-install",instances:{worker:{command:["/bin/sh",$root+"/speedify-install.sh"],stdout:false,stderr:false}}}')
        jq -n --argjson at "$(date +%s)" '{status:"running",message:"Preparing the vendor download.",updated_at:$at}' > "$QM_RUN/speedify-job.new" && mv "$QM_RUN/speedify-job.new" "$QM_RUN/speedify-job.json" || sp_reject 'Could not record the installation request.'
        ubus call service set "$spec" >/dev/null || sp_reject 'Could not start installation.'
        sp_status;exit
    fi
    sp_installed || sp_reject 'Install Speedify first.'
    if [ "$action" = activation ];then
        sp_running || sp_reject 'Start Speedify first.'
        activation=$(sp_cli activationcode) || sp_reject 'Speedify could not generate an activation code. Check its Internet access.'
        printf '%s' "$activation" | jq -e '(.activationCode|type)=="string" and (.activationUrl|startswith("https://my.speedify.com/activate?"))' >/dev/null || sp_reject 'The publisher returned an unexpected activation URL.'
        jq -n --argjson activation "$activation" '{success:true,activation:{code:$activation.activationCode,url:$activation.activationUrl}}';exit
    fi
    exec 8>"$QM_RUN/deploy.lock";sp_lock 8 || sp_reject 'A QManager update is running.'
    exec 7>"$QM_RUN/network-write.lock";sp_lock 7 || sp_reject 'A network or SIM operation is running.'
    boot=$(jq -r '.boot_enabled//false' "$sp_config") || boot=false
    wanted=$(jq -r '.connect_requested//false' "$sp_config") || wanted=false
    case "$action" in
    start) sp_start || sp_reject 'Speedify did not start. Refresh its status.';;
    stop) sp_save "$boot" false && sp_stop || sp_reject 'Stopping Speedify needs inspection.';;
    boot)
        enabled=$(printf '%s' "$POST_DATA" | jq -er '.enabled|select(type=="boolean")|tostring') || sp_reject 'Choose a boot preference.'
        sp_save "$enabled" "$wanted" || sp_reject 'Could not save the boot preference.';;
    connect)
        sp_running || sp_reject 'Start Speedify first.'
        state=$(sp_cli state | jq -r .state) || sp_reject 'Speedify status is unreadable.'
        [ "$state" != LOGGED_OUT ] || sp_reject 'Activate this router with your Speedify Router License first.'
        sp_cli pep off >/dev/null && sp_cli transport udp >/dev/null || sp_reject 'This account has not unlocked UDP/PEP settings. Complete Router License activation before connecting.'
        sp_save "$boot" true && sp_cli route default on >/dev/null || { sp_save "$boot" false;sp_reject 'The connection request failed. Native LAN routing was retained.'; }
        if [ "$state" != CONNECTED ];then sp_cli connect closest >/dev/null || { sp_save "$boot" false;sp_reject 'The connection request failed. Native LAN routing was retained.'; };fi;;
    disconnect) sp_save "$boot" false && sp_lan_off && sp_cli disconnect >/dev/null || sp_reject 'Disconnect needs inspection.';;
    mode)
        mode=$(printf '%s' "$POST_DATA" | jq -er '.mode|select(.=="speed" or .=="streaming" or .=="redundant")') || sp_reject 'Choose Speed, Streaming or Redundant.'
        sp_cli mode "$mode" >/dev/null || sp_reject 'Speedify did not accept the mode.';;
    priority)
        adapter=$(printf '%s' "$POST_DATA" | jq -er '.adapter|select(.=="cellular0" or .=="wifiwan0")') || sp_reject 'Choose cellular or Wi-Fi WAN.'
        priority=$(printf '%s' "$POST_DATA" | jq -er '.priority|select(.=="automatic" or .=="always" or .=="secondary" or .=="backup" or .=="never")') || sp_reject 'Choose a supported connection priority.'
        sp_cli adapter priority "$adapter" "$priority" >/dev/null || sp_reject 'Speedify did not accept the priority.';;
    esac
    sp_collect_status || true
    sp_status;;
*) cgi_method_not_allowed;;
esac
