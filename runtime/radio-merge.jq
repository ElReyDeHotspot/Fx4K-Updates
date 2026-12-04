# Overlay current, bounded QMI queries on the native Inseego status contract.
def bandScs($band): {"N2":15,"N5":15,"N25":15,"N66":15,"N71":15,"N41":30,"N77":30}[$band] // null;
def clean($value;$low;$high): if $value!=null and $value>=$low and $value<=$high then $value else null end;
if $radio.available!=true then
  .platform.qmi_available=false | .platform.qmi_errors=($radio.diagnostics//{}) |
  .system_state="degraded" | .errors += ["qmi_radio_unavailable"] |
  .carrier_aggregation={available:false,active:null,configured_secondary:null,active_secondary:null,total_lte_bandwidth_mhz:null,cells:[],source:"qualcomm-nas-qrtr"} |
  .network += {type:"",service_status:"unknown",carrier_components:[],ca_active:false,ca_count:0,nr_ca_active:null,nr_ca_count:0,nr_ca_count_complete:false,total_bandwidth_mhz:0,bandwidth_details:""} |
  .lte += {state:"unknown",band:"",earfcn:null,pci:null,bandwidth:null,cell_id:null,tac:null,rsrp:null,rsrq:null,rssi:null,sinr:null} |
  .nr += {scs:null,scs_source:null,state:"unknown",band:"",arfcn:null,pci:null,bandwidth:null,cell_id:null,tac:null,rsrp:null,rsrq:null,sinr:null}
else
  . as $base |
  ([$radio.rf[]|select(.technology=="LTE")][0]//null) as $lr |
  ([$radio.rf[]|select(.technology=="NR")]) as $nrs |
  ([$nrs[]|select(.arfcn==$radio.nr_cell.arfcn)][0]//$nrs[0]//null) as $nr |
  ($lr!=null and $radio.lte_cell!=null and $radio.lte_cell.channel16==($lr.arfcn%65536)) as $lteCellMatches |
  ($lr!=null and $radio.lte_ca.available and $radio.lte_ca.pcc.band==$lr.band and $radio.lte_ca.pcc.channel16==($lr.arfcn%65536) and (if $lteCellMatches then $radio.lte_ca.pcc.pci==$radio.lte_cell.pci else true end)) as $caMatches |
  ($nr!=null and $radio.nr_cell!=null and $radio.nr_cell.arfcn==$nr.arfcn) as $nrCellMatches |
  ($lr!=null and $nr==null and $five.mode=="0" and $five.data_connected=="1" and $radio.signal.nr.rsrp!=null and (($five.band|try tonumber catch 0)>0)) as $nsaReported |
  ($lr!=null and $radio.vendor_ca[0].band==($lr.band[1:]|try tonumber catch null) and $radio.vendor_ca[0].earfcn==$lr.arfcn) as $vendorMatches |
  (if $nr!=null and $lr!=null or $nsaReported then "5G-NSA" elif $nr!=null then "5G-SA" elif $lr!=null then "LTE" else $base.network.type end) as $type |
  ($nr!=null and $nrCellMatches and $radio.nr_carriers.available==true and
    any($radio.nr_carriers.serving_arfcns[]; .==$nr.arfcn)) as $nrFreqMatches |
  ($nrFreqMatches and $radio.nr_carriers.rrc_state=="connected") as $nrConnected |
  ($base.lte + {
    state:(if $lr!=null then "connected" else "inactive" end),band:($lr.band//""),earfcn:$lr.arfcn,bandwidth:$lr.bandwidth,
    pci:(if $lteCellMatches then $radio.lte_cell.pci elif $caMatches then $radio.lte_ca.pcc.pci else null end),
    cell_id:(if $lteCellMatches then $radio.lte_cell.cell_id else null end),tac:(if $lteCellMatches then $radio.lte_cell.tac else null end),
    rsrp:(if $lr!=null then $radio.signal.lte.rsrp else null end),rsrq:(if $lr!=null then $radio.signal.lte.rsrq else null end),
    sinr:(if $lr!=null then $radio.signal.lte.sinr else null end),rssi:(if $lr!=null then $radio.signal.lte.rssi else null end),source:"qualcomm-nas-qrtr"
  }) as $lte |
  ($base.nr + {
    state:(if $nr!=null or $nsaReported then "connected" else "inactive" end),
    band:(if $nr!=null then $nr.band elif $nsaReported then "N"+$five.band else "" end),
    arfcn:(if $nr!=null then $nr.arfcn elif $nsaReported then ($five.channel|try tonumber catch null)|if .>=123400 and .<=3279165 then . else null end else null end),
    bandwidth:(if $nr!=null then $nr.bandwidth elif $nsaReported then ($five.bandwidth|try tonumber catch null)|clean(.;1;400) else null end),
    pci:(if $nrCellMatches then $radio.nr_cell.pci elif $nsaReported then ($five.pci|try tonumber catch null)|clean(.;0;1007) else null end),
    cell_id:(if $nrCellMatches then $radio.nr_cell.cell_id else null end),tac:(if $nrCellMatches then $radio.nr_cell.tac else null end),
    rsrp:(if $nrCellMatches then $radio.nr_cell.rsrp elif $nsaReported then $radio.signal.nr.rsrp else null end),
    rsrq:(if $nrCellMatches then $radio.nr_cell.rsrq elif $nsaReported then $radio.signal.nr.rsrq else null end),
    sinr:(if $nrCellMatches then $radio.nr_cell.sinr elif $nsaReported then $radio.signal.nr.sinr else null end),source:"qualcomm-nas-qrtr"
  }) as $nrStatus |
  ([if $lr!=null then {type:"PCC",technology:"LTE",band:$lr.band,earfcn:$lr.arfcn,bandwidth_mhz:($lr.bandwidth//0),pci:$lte.pci,rsrp:$lte.rsrp,rsrq:$lte.rsrq,rssi:$lte.rssi,sinr:$lte.sinr} else empty end] +
   [if $caMatches then $radio.lte_ca.secondary[]|select(.state==2 and (.band|startswith("B")))|. as $secondary|
      (if $vendorMatches then [$radio.vendor_ca[]|select(.pci==$secondary.pci and .band==($secondary.band[1:]|tonumber) and (.earfcn%65536)==$secondary.channel16)][0]//null else null end) as $vendor |
      {type:"SCC",technology:"LTE",band:.band,earfcn:($vendor.earfcn//(if (.band[1:]|tonumber)<65 then .channel16 else null end)),bandwidth_mhz:(.bandwidth//0),pci:.pci,
       rsrp:clean($vendor.rsrp;-156;-31),rsrq:(if clean($vendor.rsrp;-156;-31)!=null then clean($vendor.rsrq;-43;20) else null end),
       rssi:(if clean($vendor.rsrp;-156;-31)!=null then clean($vendor.rssi;-120;-25) else null end),sinr:(if clean($vendor.rsrp;-156;-31)!=null then clean($vendor.snr;-23;40) else null end)}
    else empty end] +
   [if $nrStatus.state=="connected" then {type:(if $lr!=null then "SCC" else "PCC" end),technology:"NR",band:$nrStatus.band,earfcn:$nrStatus.arfcn,bandwidth_mhz:($nrStatus.bandwidth//0),pci:$nrStatus.pci,rsrp:$nrStatus.rsrp,rsrq:$nrStatus.rsrq,rssi:null,sinr:$nrStatus.sinr} else empty end]
   + [if $nrConnected then $radio.nr_carriers.serving_arfcns[] | select(.!=$nr.arfcn) | . as $channel |
      ([$radio.nr_carriers.details[]|select(.arfcn==$channel)][0]//null) as $detail |
      ([$radio.nr_configuration.cells[]?|select(.arfcn==$channel)][0]//null) as $configured |
      {type:"SCC",technology:"NR",band:($configured.band//$detail.band//"NR"),earfcn:$channel,bandwidth_mhz:$configured.bandwidth_mhz,pci:($configured.pci//$detail.pci),
       rsrp:$detail.rsrp,rsrq:null,rssi:null,sinr:null,scs:($configured.scs_khz//$detail.scs),
       state:"serving",activation_state:"unknown",source:"qualcomm-nas-serving-frequencies",
       configuration_source:(if $configured!=null then "qualcomm-nas-bwp-configuration" else null end),
       configuration_reported_at:(if $configured!=null then $radio.nr_configuration.reported_at else null end)}
      else empty end]
   | unique_by([.technology,.band,.pci,.earfcn])|sort_by([(if .type=="PCC" then 0 else 1 end),.technology,.earfcn])) as $carriers |
  ([$carriers[]|select(.technology=="LTE")]|length) as $lteCount |
  ([$carriers[]|select(.technology=="NR")]|length) as $nrCount |
  .modem_reachable=true | .system_state="normal" | .last_successful_poll=.timestamp |
  .errors |= map(select(.!="modem_timeout")) |
  .lte=$lte | .nr=$nrStatus |
  .carrier_aggregation=(if $caMatches then
    ([{role:"PCC",technology:"LTE",band:$lr.band,earfcn:$lr.arfcn,pci:$radio.lte_ca.pcc.pci,
       bandwidth_mhz:$radio.lte_ca.pcc.bandwidth,state:"primary"}] +
     [$radio.lte_ca.secondary[] | . as $s |
       (if $vendorMatches then [$radio.vendor_ca[]|select(.pci==$s.pci and .band==($s.band[1:]|tonumber) and (.earfcn%65536)==$s.channel16)][0]//null else null end) as $v |
       {role:"SCC",technology:"LTE",band:$s.band,pci:$s.pci,
        earfcn:($v.earfcn//(if ($s.band[1:]|tonumber)<65 then $s.channel16 else null end)),bandwidth_mhz:$s.bandwidth,
        state:(if $s.state==2 then "active" elif $s.state==1 then "inactive" elif $s.state==0 then "not_configured" else "unknown" end)}]) as $cells |
    {available:true,active:([$cells[]|select(.state=="active")]|length>0),
     configured_secondary:([$cells[]|select(.state=="active" or .state=="inactive")]|length),
     active_secondary:([$cells[]|select(.state=="active")]|length),
     total_lte_bandwidth_mhz:([$cells[]|select(.state=="primary" or .state=="active")|.bandwidth_mhz] | if all(.[];.!=null) then add else null end),
     cells:$cells,source:"qualcomm-nas-qrtr"}
    else {available:false,active:null,configured_secondary:null,active_secondary:null,total_lte_bandwidth_mhz:null,cells:[],source:"qualcomm-nas-qrtr"} end) |
  .carrier_aggregation.vendor_reported=(if $vendorMatches and $radio.vendor_ca[0].pci==$lte.pci then
    [.carrier_aggregation.cells[]|[.band,.earfcn,.pci]] as $known |
    [$radio.vendor_ca[1:][] | select(.band>0 and .earfcn>=0 and .pci>=0 and .pci<=503) |
      {band:("B"+(.band|tostring)),earfcn:.earfcn,pci:.pci} | . as $entry |
      select(any($known[]; .==[$entry.band,$entry.earfcn,$entry.pci])|not)]
    else [] end) |
  .nr_carrier_aggregation={available:$nrFreqMatches,
    active:(if $nrFreqMatches then ($nrConnected and $nrCount>1) else null end),
    rrc_state:($radio.nr_carriers.rrc_state//"unknown"),
    serving_arfcns:(if $nrFreqMatches then $radio.nr_carriers.serving_arfcns else [] end),
    serving_frequency_count:(if $nrFreqMatches then ($radio.nr_carriers.serving_arfcns|length) else null end),
    secondary_arfcns:(if $nrFreqMatches then [$radio.nr_carriers.serving_arfcns[]|select(.!=$nr.arfcn)] else [] end),
    activation_detail_reported:false,configuration_detail_reported:($radio.nr_configuration.available//false),
    configuration_reported_at:($radio.nr_configuration.reported_at//null),
    configuration_validated_at:($radio.nr_configuration.validated_at//null),
    configuration_age_seconds:($radio.nr_configuration.report_age_seconds//null),
    bandwidth_basis:(if $radio.nr_configuration.available==true then "configured-serving-channels" else "reported-serving-channels" end),
    activity_basis:"rrc-connected-multiple-serving-frequencies",source:"qualcomm-nas-serving-frequencies"} |
  .nr.scs=(if .nr.state=="connected" then bandScs(.nr.band) else null end) |
  .nr.scs_source=(if .nr.scs!=null then "band-default" else null end) |
  .lte.enodeb_id=(if .lte.cell_id!=null then (.lte.cell_id/256|floor) else null end) |
  .lte.sector_id=(if .lte.cell_id!=null then .lte.cell_id%256 else null end) |
  .network += {type:$type,service_status:"connected",ca_active:($lteCount>1),ca_count:$lteCount,nr_ca_active:.nr_carrier_aggregation.active,nr_ca_count:$nrCount,
    nr_ca_count_complete:$nrConnected,
    carrier_components:$carriers,total_bandwidth_mhz:(if all($carriers[];.bandwidth_mhz!=null) then ([$carriers[].bandwidth_mhz]|add//0) else null end),
    known_bandwidth_mhz:([$carriers[].bandwidth_mhz//0]|add//0),total_bandwidth_complete:all($carriers[];.bandwidth_mhz!=null),
    bandwidth_details:([$carriers[]|.band+": "+(if .bandwidth_mhz!=null then (.bandwidth_mhz|tostring)+" MHz" else "bandwidth not reported" end)]|join(" + "))} |
  .device.temperature=([$radio.thermals[]|select(.name=="sdr0")|.celsius][0]//null) |
  .device.ca_read_mono=.mono |
  .platform += {qmi_available:true,carrier_aggregation_reported:true,nr_secondary_detail_reported:($nrConnected and $nrCount>1 and all($carriers[]|select(.technology=="NR" and .type=="SCC");.pci!=null)),
    nr_secondary_frequencies_reported:$nrFreqMatches,nr_ca_source:"qualcomm-nas-serving-frequencies",
    nr_ca_signal_query_error:$radio.nr_carriers.signal_info_error,nr_frequency_query_error:$radio.nr_carriers.frequency_query_error,
    nr_channel_units_validated:($nr!=null),native_nr_channel:($five.channel|try tonumber catch null),
    thermal_sensors:$radio.thermals,qmi_errors:$radio.diagnostics,lte_ca_query_error:$radio.lte_ca.qmi_error,
    configured_lte_secondaries:($radio.lte_ca.secondary|length),activated_lte_secondaries:([$radio.lte_ca.secondary[]|select(.state==2)]|length),
    qmi_source:"qualcomm-nas-qrtr",nr_cell_consistent:$nrCellMatches}
end
