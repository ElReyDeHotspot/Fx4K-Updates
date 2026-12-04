# FR1 channel width from NRB and SCS: ETSI TS 138 104 v16.21.0 table 5.3.2-1.
# These are configured channel widths, not instantaneous scheduled resources.
def width($c):
  {"15":{"25":5,"52":10,"79":15,"106":20,"133":25,"160":30,"216":40,"270":50},
   "30":{"11":5,"24":10,"38":15,"51":20,"65":25,"78":30,"106":40,"133":50,"162":60,"189":70,"217":80,"245":90,"273":100},
   "60":{"11":10,"18":15,"24":20,"31":25,"38":30,"51":40,"65":50,"79":60,"93":70,"107":80,"121":90,"135":100}}
  [$c.scs_khz|tostring][$c.bandwidth_prb|tostring] // null;
. as $radio |
($config // {}) as $c |
(if ($c.timestamp|type)=="number" and ($c.cells|type)=="array" then
 $now >= $c.timestamp and $now-$c.timestamp <= 86400 and
 (($now-$c.timestamp <= 15) or
  ($c.validation_basis=="matching-live-serving-context" and ($c.validated_at|type)=="number" and $now>=$c.validated_at and $now-$c.validated_at<=15)) and ($c.cells|length)<=8 and
 ([$c.cells[].arfcn]|unique|length)==($c.cells|length) and
 $radio.nr_cell != null and any($c.cells[];.arfcn==$radio.nr_cell.arfcn and .pci==$radio.nr_cell.pci)
 else false end) as $matches |
.nr_configuration={available:$matches,reported_at:(if $matches then $c.timestamp else null end),
  validated_at:(if $matches then ($c.validated_at//$c.timestamp) else null end),
  report_age_seconds:(if $matches then $now-$c.timestamp else null end),
  cells:(if $matches then [$c.cells[] |
    ($enums[0].bands[.band_enum|tostring] // "") as $band |
    select(($band|startswith("N")) and .pci>=0 and .pci<=1007 and .arfcn>0) |
    . + {band:$band,bandwidth_mhz:(if ($band[1:]|tonumber)<257 then width(.) else null end)}]
    else [] end),source:"qualcomm-nas-bwp-configuration"}
