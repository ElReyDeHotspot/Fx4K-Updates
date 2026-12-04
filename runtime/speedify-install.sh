#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/speedify-native.sh"
umask 077
job(){ jq -n --arg status "$1" --arg message "$2" --argjson at "$(date +%s)" '{status:$status,message:$message,updated_at:$at}' > "$QM_RUN/speedify-job.new" && mv "$QM_RUN/speedify-job.new" "$QM_RUN/speedify-job.json"; }
fail(){ job error "$1";exit 1; }
exec 9>"$QM_RUN/speedify-install.lock";flock -n 9 || exit 1
job running 'Downloading the verified ARM64 Speedify client from its publisher.'
version=$(jq -er .version "$sp_meta") && digest=$(jq -er .sha256 "$sp_meta") || fail 'Package metadata is unavailable.'
case "$version" in ''|*[!0-9.-]*) fail 'Invalid package version.';;esac
archive=$(mktemp "$QM_RUN/speedify-package.XXXXXX") || fail 'Could not create a download file.'
stage=''
cleanup(){ rm -f "$archive";case "$stage" in "$sp_base"/.install.*) rm -rf "$stage";;esac; }
trap cleanup EXIT INT TERM
curl -q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 90 --max-filesize 16777216 "$(jq -r .url "$sp_meta")" -o "$archive" || fail 'Speedify download failed; existing software was retained.'
[ "$(sha256sum "$archive"|cut -d' ' -f1)" = "$digest" ] || fail 'The publisher package has changed. A reviewed QManager metadata update is required.'
if [ ! -e "$sp_base" ] && [ ! -L "$sp_base" ];then mkdir -m 700 "$sp_base" && printf '1\n' > "$sp_base/$sp_marker" || fail 'Could not create private storage.';fi
sp_owned || fail 'Private Speedify storage is not owned by QManager.'
if [ ! -e "$sp_base/$version" ] && [ ! -L "$sp_base/$version" ];then
    stage=$(mktemp -d "$sp_base/.install.XXXXXX") || fail 'Could not stage the vendor client.'
    tar -xzOf "$archive" ./data.tar.gz | tar -xz -C "$stage" ./usr/share/speedify || fail 'Vendor payload extraction failed.'
    p=$stage/usr/share/speedify
    [ "$(sha256sum "$p/speedify"|cut -d' ' -f1)" = "$(jq -r .daemon_sha256 "$sp_meta")" ] && [ "$(sha256sum "$p/speedify_cli"|cut -d' ' -f1)" = "$(jq -r .cli_sha256 "$sp_meta")" ] || fail 'Extracted executable hashes did not match.'
    printf '%s\n' "$digest" > "$stage/package.sha256"
    mv "$stage" "$sp_base/$version" || fail 'Could not finish installation.'
    stage=''
fi
sp_installed || fail 'The installed client is not valid.'
job running 'Downloading Speedify’s official graphical interface.'
if ! sp_gui_installed;then
    curl -q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 90 --max-filesize 16777216 "$(jq -r .gui_url "$sp_meta")" -o "$archive" || fail 'The official GUI download failed. Retry installation.'
    gui_digest=$(jq -r .gui_sha256 "$sp_meta")
    [ "$(sha256sum "$archive"|cut -d' ' -f1)" = "$gui_digest" ] || fail 'The official GUI package changed; reviewed metadata is required.'
    stage=$(mktemp -d "$sp_base/.install.XXXXXX") || fail 'Could not stage the official interface.'
    tar -xzOf "$archive" ./data.tar.gz | tar -xz -C "$stage" ./usr/share/luci-app-speedify/docroot || fail 'GUI extraction failed.'
    [ -f "$stage/usr/share/luci-app-speedify/docroot/index.html.gz" ] || fail 'The official GUI entry point is missing.'
    dest="$sp_base/$version/usr/share/luci-app-speedify"
    [ ! -e "$dest" ] && [ ! -L "$dest" ] || fail 'An incomplete GUI directory needs inspection.'
    mv "$stage/usr/share/luci-app-speedify" "$dest" || fail 'Could not finish GUI installation.'
    printf '%s\n' "$gui_digest" > "$dest/package.sha256"
    rm -rf "$stage";stage=''
fi
for d in config keys;do [ ! -L "$sp_base/$d" ] || fail 'Private directory is a symlink.';mkdir -p "$sp_base/$d";chmod 700 "$sp_base/$d";done
exec 8>"$QM_RUN/deploy.lock";sp_lock 8 || fail 'A QManager update is busy. Retry installation.'
exec 7>"$QM_RUN/network-write.lock";sp_lock 7 || fail 'A network operation is busy. Retry installation.'
job running 'Starting isolated Speedify controls and preparing independent WAN paths.'
[ -e "$sp_config" ] || sp_save false false || fail 'Could not save the installation setting.'
sp_start || fail 'Speedify is downloaded, but startup or WAN preparation needs inspection.'
sp_collect_status || true
job complete 'Speedify is installed. Activate a Router License, then connect from WAN Bonding.'
