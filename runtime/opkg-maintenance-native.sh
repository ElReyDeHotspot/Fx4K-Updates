#!/bin/sh
# One-time repair of generated vendor feed URLs; preserve custom repositories.
pm_root=${PM_ROOT:-/}
pm_dist=$pm_root/etc/opkg/distfeeds.conf
pm_marker=$QM_ROOT/state/opkg-feed-repair-v1.json
pm_backup=$QM_ROOT/state/opkg-feed-backup-v1
pm_applied(){ [ ! -L "$pm_marker" ] && jq -e '.schema==1 and .applied==true' "$pm_marker" >/dev/null 2>&1; }
pm_candidate(){
    awk '
      BEGIN {base="https://downloads.openwrt.org/releases/23.05.4/"; arch="packages/aarch64_cortex-a53/"; archive="https://archive.openwrt.org/releases/23.05.4/"}
      $1=="src/gz" && $2=="openwrt_core" && $3==base "targets/sdx75/generic/packages" {print "# QManager: unavailable public vendor target: " $0;next}
      $1=="src/gz" && $2 ~ /^openwrt_(nvtl|qti)/ {name=$2;sub(/^openwrt_/,"",name);if($3==base arch name){print "# QManager: unavailable public vendor feed: " $0;next}}
      $1=="src/gz" && ($2=="openwrt_base" || $2=="openwrt_packages" || $2=="openwrt_routing") {name=$2;sub(/^openwrt_/,"",name);if($3==base arch name){print "src/gz " $2 " " archive arch name;next}}
      {print}
    ' "$pm_dist"
}
pm_repair(){
    local new changed=false before backup
    pm_applied && return 0
    [ -f "$pm_dist" ] && [ ! -L "$pm_dist" ] && [ "$(stat -c %u "$pm_dist")" = 0 ] || return 1
    [ ! -L "$pm_marker" ] && [ ! -e "$pm_marker.new" ] && [ ! -L "$pm_marker.new" ] || return 1
    new=$(mktemp "$pm_root/etc/opkg/.qmi-distfeeds.XXXXXXXX") || return 1
    if ! pm_candidate > "$new";then rm -f "$new";return 1;fi
    before=$(sha256sum "$pm_dist" | cut -d' ' -f1)
    if ! cmp -s "$new" "$pm_dist";then
        [ ! -e "$pm_backup" ] && [ ! -L "$pm_backup" ] || { rm -f "$new";return 1; }
        mkdir "$pm_backup" && chmod 700 "$pm_backup" && cp -p "$pm_dist" "$pm_backup/distfeeds.conf" || { rm -f "$new";return 1; }
        [ "$(sha256sum "$pm_backup/distfeeds.conf"|cut -d' ' -f1)" = "$before" ] || { rm -f "$new";return 1; }
        chmod "$(stat -c %a "$pm_dist")" "$new" && chown "$(stat -c %u "$pm_dist"):$(stat -c %g "$pm_dist")" "$new" && chcon --reference="$pm_dist" "$new" || { rm -f "$new";return 1; }
        mv "$new" "$pm_dist" || { rm -f "$new";return 1; }
        changed=true
    else rm -f "$new";fi
    jq -n --argjson changed "$changed" --arg before "$before" --arg after "$(sha256sum "$pm_dist"|cut -d' ' -f1)" --argjson at "$(date +%s)" '{schema:1,applied:true,changed:$changed,before_sha256:$before,after_sha256:$after,updated_at:$at}' > "$pm_marker.new" && chmod 600 "$pm_marker.new" && mv "$pm_marker.new" "$pm_marker" && sync
}
pm_speedtest(){
    local target=/usr/bin/ndt7-client link=$pm_root/usr/bin/speedtest
    [ -x "$pm_root$target" ] || return 1
    if [ -L "$link" ];then [ "$(readlink "$link")" = "$target" ] && return 0;[ "$(readlink "$link")" = ndt7-client ] && return 0;return 1;fi
    [ ! -e "$link" ] || return 1
    ln -s "$target" "$link"
}
