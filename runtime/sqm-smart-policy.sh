#!/bin/sh
# Rank valid measurements by grade first, then retained capacity in both directions.
sqm_smart_select(){
    jq -s --argjson up "$1" --argjson down "$2" --argjson minimum "${4:-1}" '
      map(select(.result.status=="complete" and .result.grade!=null)|
        . as $trial | . + {rank:(["A+","A","B","C","D","F"]|index($trial.result.grade))}) |
      group_by([.config.device,.config.upload_kbps,.config.download_kbps]) |
      map(. as $group|sort_by([.rank,.result.worst_added_ms])|last|
        .+{samples:($group|length),retained:(.config.upload_kbps/$up+.config.download_kbps/$down)}) |
      map(select(.samples>=$minimum)) |
      sort_by([.rank,(-.retained),.result.worst_added_ms]) | .[0] // empty' "$3"
}
sqm_smart_rates(){
    # Begin below measured capacity. Subsequent probes target only congested directions.
    jq -n --argjson up "$1" --argjson down "$2" --argjson prev "$3" --argjson result "$4" '
      def bounded($x;$cap):[$cap,([100,($x/100|floor)*100]|max)]|min|floor;
      if $prev==null then {upload_kbps:bounded($up*0.85;$up),download_kbps:bounded($down*0.85;$down)}
      elif $result.grade=="A+" then
        {upload_kbps:bounded([($prev.upload_kbps*1.12),($up*0.95)]|min;$up),download_kbps:bounded([($prev.download_kbps*1.12),($down*0.95)]|min;$down)}
      else {upload_kbps:bounded((if $result.upload_added_ms>=4 then $prev.upload_kbps*0.65 else $prev.upload_kbps end);$up),
        download_kbps:bounded((if $result.download_added_ms>=4 then $prev.download_kbps*0.65 else $prev.download_kbps end);$down)} end'
}
