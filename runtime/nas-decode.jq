# Public libqmi NAS wire layouts. No jq regex dependency on the vendor build.
def field($reply;$id):
  if $reply.success==true then ([$reply.tlvs[]?|select(.type==$id)|.data] | if length==1 then .[0] else null end) else null end;
def le($bytes;$offset;$count):
  if ($bytes|type)=="array" and ($bytes|length)>=$offset+$count then
    $bytes[$offset:$offset+$count]|reverse|reduce .[] as $byte (0;.*256+$byte)
  else null end;
def be($bytes): if ($bytes|type)=="array" then reduce $bytes[] as $byte (0;.*256+$byte) else null end;
def s16($bytes;$offset): le($bytes;$offset;2) | if .==null then null elif .>=32768 then .-65536 else . end;
def band($number): $enums[0].bands[$number|tostring]//null;
def bw($number): $enums[0].bandwidths[$number|tostring]//null;
def metric($value;$low;$high): if $value!=null and $value>=$low and $value<=$high then $value else null end;
def ca_cell($bytes;$offset;$secondary):
  (band(le($bytes;$offset+8;2))) as $band |
  if $band==null or ($bytes|length)<$offset+(if $secondary then 14 else 10 end) or le($bytes;$offset;2)>503 then null else {
    band:$band,pci:le($bytes;$offset;2),channel16:le($bytes;$offset+2;2),bandwidth:bw(le($bytes;$offset+4;4)),
    state:(if $secondary then le($bytes;$offset+10;4) else 2 end)
  } end;
# NAS 0xD2: TLV 0x1C is SERVING, 0x1D is NEIGHBOR. Never mix them.
# NAS 0x15C: NR5G CA signal information (may return NotSupported).
def nr_freqs($bytes):
  if ($bytes|type)=="array" and ($bytes|length)>0 and $bytes[0]<=8 and
     ($bytes|length)==1+4*$bytes[0] then
    [range(0;$bytes[0]) as $i | le($bytes;1+4*$i;4)] |
    if all(.[];.>0 and .<=3279165) and (unique|length)==length then . else null end
  else null end;
(field($arfcn[0];27)) as $rrc_bytes |
(if ($rrc_bytes|length)==4 then le($rrc_bytes;0;4) else null end) as $rrc |
(nr_freqs(field($arfcn[0];28))) as $nr_serving |
(field($nr_ca[0];16)) as $nr_configured |
(field($nr_ca[0];17)) as $nr_sig |
(if ($nr_configured|length)==1 and $nr_configured[0]==1 and
    ($nr_sig|length)>0 and $nr_sig[0]<=16 and ($nr_sig|length)==1+15*$nr_sig[0] then
   [range(0;$nr_sig[0]) as $i | (1+15*$i) as $o |
    {band:band(le($nr_sig;$o;2)),scs:([15,30,60,120,240][le($nr_sig;$o+2;4)]//null),
     pci:le($nr_sig;$o+6;2),arfcn:le($nr_sig;$o+8;4),
     signal_valid:le($nr_sig;$o+12;1),rsrp:(if le($nr_sig;$o+12;1)==1 then metric(s16($nr_sig;$o+13);-156;-31) else null end)}] |
   if all(.[];(.band//""|startswith("N")) and .scs!=null and .pci<=1007 and
          .arfcn>0 and .arfcn<=3279165 and (.signal_valid==0 or .signal_valid==1)) and
      (map(.arfcn)|unique|length)==length then . else [] end
 else [] end) as $nr_details |
(field($rf[0];17)) as $extended |
(field($rf[0];18)) as $widths |
(if ($extended|length)>0 and $extended[0]<=64 and ($extended|length)==1+7*$extended[0] then
  [range(0;$extended[0]) as $index | (1+7*$index) as $offset |
   le($extended;$offset;1) as $rat | band(le($extended;$offset+1;2)) as $band |
   select(($rat==8 and ($band//""|startswith("B"))) or ($rat==12 and ($band//""|startswith("N")))) |
   {technology:(if $rat==8 then "LTE" else "NR" end),band:$band,arfcn:le($extended;$offset+3;4),
    bandwidth:(if ($widths|length)>0 and ($widths|length)==1+5*$widths[0] and $index<$widths[0] and $widths[1+5*$index]==$rat then bw(le($widths;2+5*$index;4)) else null end)}|
    select(if .technology=="NR" then .arfcn>0 and .arfcn<=3279165 else .arfcn>=0 and .arfcn<=262143 end)]
 else [] end) as $carriers |
(field($cell[0];47)) as $nr |
(field($cell[0];46)) as $nr_channel |
(field($cell[0];19)) as $lte |
(field($signal[0];20)) as $lte_signal |
(field($signal[0];23)) as $nr_signal |
(field($signal[0];24)) as $nr_rsrq |
(field($ca[0];19)) as $pcc |
(field($ca[0];21)) as $scells |
(field($ca[0];18)) as $scell |
{
  available:($rf[0].success==true and ($carriers|length)>0),read_at:$now,rf:$carriers,
  nr_cell:(if ($nr|length)==22 and (le($nr;6;8)<=68719476735) and le($nr;14;2)<=1007 then {
    arfcn:le($nr_channel;0;4),tac:be($nr[3:6]),cell_id:le($nr;6;8),pci:le($nr;14;2),
    rsrq:metric(s16($nr;16)/10;-43;20),rsrp:metric(s16($nr;18)/10;-156;-31),sinr:metric(s16($nr;20)/10;-23;40)
  } else null end),
  lte_cell:(if ($lte|length)>=19 and ($lte|length)==19+10*$lte[18] and le($lte;12;2)<=503 then {
    idle:($lte[0]==1),tac:le($lte;4;2),cell_id:le($lte;6;4),channel16:le($lte;10;2),pci:le($lte;12;2)
  } else null end),
  signal:{
    lte:(if ($lte_signal|length)==6 and metric(s16($lte_signal;2);-156;-31)!=null then {rssi:metric((if $lte_signal[0]>=128 then $lte_signal[0]-256 else $lte_signal[0] end);-120;-25),
      rsrq:metric((if $lte_signal[1]>=128 then $lte_signal[1]-256 else $lte_signal[1] end);-43;20),rsrp:metric(s16($lte_signal;2);-156;-31),sinr:metric(s16($lte_signal;4)/10;-23;40)} else null end),
    nr:(if ($nr_signal|length)==4 and metric(s16($nr_signal;0);-156;-31)!=null then {rsrp:metric(s16($nr_signal;0);-156;-31),sinr:metric(s16($nr_signal;2)/10;-23;40),rsrq:metric(s16($nr_rsrq;0);-43;20)} else null end)
  },
  nr_carriers:{available:($nr_serving!=null and ($rrc==0 or $rrc==1 or $rrc==2)),
    rrc_state:(if $rrc==0 then "idle" elif $rrc==1 then "connected" elif $rrc==2 then "inactive" else "unknown" end),
    serving_arfcns:($nr_serving//[]),details:$nr_details,
    signal_info_error:($nr_ca[0].qmi_error//null),frequency_query_error:($arfcn[0].qmi_error//null),
    source:"qualcomm-nas-serving-frequencies"},
  lte_ca:{available:($ca[0].success==true and ca_cell($pcc;0;false)!=null and
      (if $scells!=null then ($scells|length)>0 and $scells[0]<=32 and ($scells|length)==1+15*$scells[0] and
        all(range(0;$scells[0]); . as $index | ca_cell($scells;1+15*$index;true) as $cell | $cell!=null and $cell.state>=0 and $cell.state<=2)
       elif $scell!=null then ($scell|length)==14 and ca_cell($scell;0;true)!=null
       else true end)),qmi_error:($ca[0].qmi_error//null),pcc:ca_cell($pcc;0;false),
    secondary:(if ($scells|length)>0 and $scells[0]<=32 and ($scells|length)==1+15*$scells[0] then
      [range(0;$scells[0]) as $index|ca_cell($scells;1+15*$index;true)|select(.!=null)]
      elif ($scell|length)==14 then [ca_cell($scell;0;true)|select(.!=null)] else [] end)},
  # Additional TLVs are retained in the private raw cache, never guessed here.
  diagnostics:{rf_error:($rf[0].qmi_error//null),cell_error:($cell[0].qmi_error//null),signal_error:($signal[0].qmi_error//null)},
  thermals:$thermals,source:"qualcomm-nas-qrtr"
}
