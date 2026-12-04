# Configuration indications describe changes, not a 15-second measurement.
# Retain the original report only across uninterrupted, matching live polls.
def numeric: type=="number";
. as $radio |
($previous // {}) as $p |
(if $radio.available==true and $radio.nr_carriers.available==true and
    $radio.nr_carriers.rrc_state=="connected" and $radio.nr_cell!=null and
    ($radio.nr_cell.cell_id|numeric) and ($radio.nr_cell.tac|numeric) and
    ($identity.slot==1 or $identity.slot==2) and
    ($identity.iccid|type)=="string" and ($identity.iccid|length)>0 and
    ($radio.nr_carriers.serving_arfcns|type)=="array" and
    ($radio.nr_carriers.serving_arfcns|length)>0 and
    ($radio.nr_carriers.serving_arfcns|length)<=8 and
    ([$radio.nr_carriers.serving_arfcns[]]|unique|length)==($radio.nr_carriers.serving_arfcns|length) and
    any($radio.rf[]; .technology=="NR" and .arfcn==$radio.nr_cell.arfcn) and
    any($radio.nr_carriers.serving_arfcns[]; .==$radio.nr_cell.arfcn)
 then {identity:$identity,cell:($radio.nr_cell|{arfcn,pci,cell_id,tac}),
       primary:([$radio.rf[]|select(.technology=="NR" and .arfcn==$radio.nr_cell.arfcn)|{band,bandwidth}][0]),
       lte_anchor:($radio.lte_cell//null),
       serving:($radio.nr_carriers.serving_arfcns|sort)} else null end) as $context |
($p.schema==1 and $p.boot==$boot and $context!=null and $p.context==$context and
 ($p.checked_mono|numeric) and $mono>=$p.checked_mono and $mono-$p.checked_mono<=15 and
 ($p.checked_at|numeric) and $now>=$p.checked_at and $now-$p.checked_at<=15) as $continuous |
(if $continuous then $p.epoch
 elif $p.schema==1 and ($p.boot!=$boot or $now<$p.checked_at or $mono<$p.checked_mono) then $now
 elif $p.schema==1 and $p.boot==$boot and ($p.checked_at|numeric) and $p.checked_at<=$now
 then ([$p.checked_at,$now-15]|max) else $now-15 end) as $epoch |
($config // {}) as $c |
(if $context!=null and ($c.timestamp|numeric) and ($c.cells|type)=="array" then
 $c.timestamp>=$epoch and $now>=$c.timestamp and $now-$c.timestamp<=86400 and
 ($c.cells|length)>0 and ($c.cells|length)<=8 and
 ([$c.cells[].arfcn]|unique|length)==($c.cells|length) and
 all($c.cells[]; (.arfcn|numeric) and (.pci|numeric) and .pci>=0 and .pci<=1007 and (.band_enum|numeric)) and
 any($c.cells[]; .arfcn==$context.cell.arfcn and .pci==$context.cell.pci)
 else false end) as $valid |
(if $valid and
   (($continuous and $p.configuration==$config) or $now-$c.timestamp<=15)
 then $config else null end) as $selected |
{schema:1,boot:$boot,context:$context,epoch:(if $selected==null then $now else $epoch end),checked_at:$now,checked_mono:$mono,
 configuration:$selected,
 effective:(if $selected!=null then $selected+{validated_at:$now,validation_basis:"matching-live-serving-context"} else null end)}
