#!/bin/sh
. /data/qmanager-inseego/native.sh
. "$QM_ROOT/lib/cgi_base.sh"
cgi_headers
case "${REQUEST_METHOD:-}" in GET) ;; *) cgi_method_not_allowed;exit;;esac
# Reuse the recorder's bounded, read-only MCU sampling rather than spawning a
# vendor client for every Home Screen poll. Never expose diagnostic logs here.
jq -n --argjson now "$(date +%s)" --slurpfile h /data/qmi-reboot-recorder/heartbeat.json '
  ($h[0]//{}) as $v | ($v.utc//0) as $utc |
  ($utc>0 and $now>=$utc and $now-$utc<=60) as $fresh |
  {success:true,sampled_at:$utc,stale:($fresh|not),
   installed:(if $fresh then $v.power.battery_installed else null end),
   percentage:(if $fresh and $v.power.battery_installed==true then $v.power.battery_percent else null end)}' 2>/dev/null ||
  printf '%s\n' '{"success":true,"stale":true,"installed":null,"percentage":null}'
