# Qualcomm UIM GET_SLOTS_STATUS 0x47 and GET_PHYSICAL_SLOT_MAPPING 0x63.
# Skip identity bytes; expose routing/card type only.
def field($r;$id): if $r.success==true then [$r.tlvs[]?|select(.type==$id)|.data]|if length==1 then .[0] else null end else null end;
def le($b;$o;$n): if $o>=0 and ($b|length)>=$o+$n then $b[$o:$o+$n]|reverse|reduce .[] as $v (0;.*256+$v) else error("short UIM field") end;
def cards($b;$n;$o):
 if $n==0 then if $o==($b|length) then [] else error("trailing card bytes") end
 else le($b;$o;4) as $present | le($b;$o+4;4) as $active | le($b;$o+8;1) as $logical | le($b;$o+9;1) as $size |
 if $size>20 or $o+10+$size>($b|length) or $present>3 or $active>1 then error("invalid card record") else
 [{present:($present==2),active:($active==1),logical_slot:$logical}]+cards($b;$n-1;$o+10+$size) end end;
def infos($b;$n;$o):
 if $n==0 then if $o==($b|length) then [] else error("trailing slot-info bytes") end
 else le($b;$o;4) as $protocol | le($b;$o+4;1) as $apps | le($b;$o+5;1) as $size | le($b;$o+6+$size;1) as $euicc |
 if $size>255 or $euicc>1 then error("invalid slot info") else
 [{is_euicc:($euicc==1)}]+infos($b;$n-1;$o+7+$size) end end;
(field($slots[0];16)) as $s | (field($slots[0];17)) as $i | (field($mapping[0];16)) as $m |
if $s==null or $i==null then error("UIM slot query unavailable") else
 le($s;0;1) as $count | le($i;0;1) as $icount |
 if $count<1 or $count>5 or $count!=$icount then error("invalid UIM arrays") else
 cards($s;$count;1) as $cards | infos($i;$icount;1) as $infos |
 [range(0;$count)|. as $idx|$cards[$idx]+$infos[$idx]+{slot:($idx+1)}] as $physical |
 (if $m!=null then le($m;0;1) as $n | if $n<1 or $n>5 or ($m|length)!=1+4*$n then error("invalid mapping") else [range(0;$n)|le($m;1+4*.;4)] end
  else [$physical[]|select(.active and .logical_slot==1)|.slot] | if length==1 then . else error("ambiguous logical mapping") end end) as $logical |
 {available:true,mapping:$logical,mapping_source:(if $m!=null then "mapping-query" else "active-slot-status" end),slots:$physical}
 end end
