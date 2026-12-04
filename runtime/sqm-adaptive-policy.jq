# Inputs: cfg, previous, now, ifindex, rx, tx, RTT samples and owned-queue counters.
def clamp($v;$lo;$hi): [$hi,([$lo,($v|floor)]|max)]|min;
. as $in |
{device:.cfg.device,adaptive:.cfg.adaptive} as $signature |
(if .previous.config==$signature and .previous.ifindex==.ifindex then .previous else null end) as $old |
.cfg.adaptive as $a |
(if $old==null then 0 else (.now-$old.now) end) as $dt |
(if $dt>0 and .rx>=$old.rx then (.rx-$old.rx)*8/$dt/1000 else 0 end) as $down |
(if $dt>0 and .tx>=$old.tx then (.tx-$old.tx)*8/$dt/1000 else 0 end) as $up |
($old.upload_kbps//$a.base_upload_kbps) as $old_up |
($old.download_kbps//$a.base_download_kbps) as $old_down |
($down<64 and $up<64) as $idle |
([range(0;2)|. as $i|$in.rtt[$i] as $r|($old.baselines[$i]//null) as $b|
  if $r==null then $b elif $b==null or $r<$b then $r
  elif $idle then $b+0.02*($r-$b) else $b end]) as $bases |
([range(0;2)|. as $i|select($in.rtt[$i]!=null and $bases[$i]!=null)|[0,($in.rtt[$i]-$bases[$i])]|max]) as $delays |
(if $delays|length>0 then $delays|min else null end) as $delay |
(if $delay!=null and $delay>$a.target_ms then ($old.high//0)+1 else 0 end) as $high |
(if $delay!=null and $delay<=($a.target_ms/2) then ($old.clean//0)+1 else 0 end) as $clean |
(($old.ticks//0)+1) as $ticks |
(($down>1000 and .qdown==($old.qdown//.qdown)) or ($up>300 and .qup==($old.qup//.qup))) as $bypass |
def direction($rate;$base;$minimum;$maximum;$load):
  ([$base*0.05,1000]|min|[64,.]|max) as $busy |
  if $ticks<3 or $delay==null or $bypass then $rate
  elif ($high>=2 or $delay>60) and $load>$busy then
    clamp($rate*(if $delay>60 then 0.8 else 0.9 end);$minimum;$maximum)
  elif $clean>=3 and $load>=$rate*0.8 then clamp($rate*1.05+100;$minimum;$maximum)
  elif $clean>=3 and $load<$busy and $rate<$base then clamp($rate+([$base*0.1,100]|max);$minimum;$base)
  else $rate end;
direction($old_up;$a.base_upload_kbps;$a.min_upload_kbps;$a.max_upload_kbps;$up) as $next_up |
direction($old_down;$a.base_download_kbps;$a.min_download_kbps;$a.max_download_kbps;$down) as $next_down |
{config:$signature,ifindex:.ifindex,now:.now,rx:.rx,tx:.tx,qup:.qup,qdown:.qdown,
 baselines:$bases,rtt:.rtt,added_ms:$delay,high:$high,clean:$clean,ticks:$ticks,
 upload_kbps:$next_up,download_kbps:$next_down,observed_upload_kbps:$up,observed_download_kbps:$down,
 status:(if $ticks<3 then "learning" elif $delay==null then "no-probes" elif $bypass then "queue-bypass"
   elif $delay>$a.target_ms and (($next_up==$a.min_upload_kbps and $up>64) or ($next_down==$a.min_download_kbps and $down>64)) then "floor-reached"
   elif $delay>$a.target_ms then "controlling-delay" else "tracking" end),
 message:(if $delay==null then "No RTT replies; holding rates."
   elif $bypass then "WAN traffic is not visible in the owned queues; holding rates. IPA coverage needs checking."
   elif $ticks<3 then "Learning reflector baselines."
   else "Upload and download adjust independently within your bounds. RTT feedback is not a certified bufferbloat grade." end)}
