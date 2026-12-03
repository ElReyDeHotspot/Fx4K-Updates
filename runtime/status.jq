def num: try tonumber catch null;
def metric($min;$max): num | if . != null and . >= $min and . <= $max then . else null end;
def emptyradio: {state:"inactive",band:"",earfcn:null,arfcn:null,bandwidth:null,pci:null,cell_id:null,enodeb_id:null,sector_id:null,tac:null,rsrp:null,rsrq:null,sinr:null,rssi:null,scs:null,ta:null};
($signal."label:tech" // "") as $tech |
($five.service_available == "1") as $has5g |
($five.data_connected == "1") as $nrConnected |
(if $has5g and $five.mode == "1" then "5G-SA" elif $has5g and $five.mode == "0" and $nrConnected then "5G-NSA" elif ($tech|contains("LTE")) then "LTE" else "" end) as $type |
(if $nrConnected then "connected" elif $type == "LTE" then "connected" else "unknown" end) as $service |
(emptyradio + {state:(if $type=="LTE" or $type=="5G-NSA" then "connected" else "inactive" end),
 band:(if $type=="LTE" or $type=="5G-NSA" then "B"+($signal.band//"") else "" end),
 earfcn:(if $type!="5G-SA" then ($signal.channel|num) else null end),
 bandwidth:(if $type!="5G-SA" then ($signal.bandwidth|num) else null end),
 pci:(if $type!="5G-SA" then ($signal.pci|num) else null end),
 cell_id:(if $type!="5G-SA" then ($signal."cell id"|num) else null end),
 tac:(if $type!="5G-SA" then ($signal.tac|num) else null end),
 rsrp:(if $type!="5G-SA" then ($signal.rsrp|metric(-156;-31)) else null end),
 rsrq:(if $type!="5G-SA" then ($signal.rsrq|metric(-43;20)) else null end),
 sinr:(if $type!="5G-SA" then ($signal.snr|metric(-23;40)) else null end),
 rssi:(if $type!="5G-SA" then ($signal.rssi|metric(-120;-25)) else null end),source:"inseego-modem2"}) as $lte |
(emptyradio + {state:(if $nrConnected then "connected" else "inactive" end),
 band:(if $nrConnected then "N"+($five.band//"") else "" end),
 arfcn:null,bandwidth:($five.bandwidth|num),pci:($five.pci|num),
 cell_id:(if $type=="5G-SA" then ($signal."cell id"|num) else null end),
 tac:(if $type=="5G-SA" then ($signal.tac|num) else null end),
 rsrp:(if $nrConnected then ($five.rsrp|metric(-156;-31)) else null end),
 rsrq:(if $nrConnected then ($five.rsrq|metric(-43;20)) else null end),
 sinr:(if $nrConnected then ($five.snr|metric(-23;40)) else null end),
 scs:null}) as $nr |
{
 timestamp:$now,mono:$uptime,system_state:(if ($signal|length)>0 then "normal" else "degraded" end),
 modem_reachable:(($signal|length)>0),last_successful_poll:(if ($signal|length)>0 then $now else 0 end),
 errors:(if ($signal|length)>0 then [] else ["modem_timeout"] end),
 network:{type:$type,sim_slot:$slot,carrier:($signal."oper name"//""),service_status:$service,
 ca_active:false,ca_count:0,nr_ca_active:false,nr_ca_count:0,total_bandwidth_mhz:0,bandwidth_details:"",carrier_components:[],
 apn:"",wan_ipv4:$wan4,wan_ipv6:$wan6,primary_dns:"",secondary_dns:"",primary_dns_v4:"",primary_dns_v6:"",secondary_dns_v4:"",secondary_dns_v6:""},
 lte:$lte,nr:$nr,
 signal_per_antenna:{lte_rsrp:[null,null,null,null],lte_rsrq:[null,null,null,null],lte_sinr:[null,null,null,null],nr_rsrp:[null,null,null,null],nr_rsrq:[null,null,null,null],nr_sinr:[null,null,null,null]},
 device:{temperature:null,cpu_usage:$cpu,memory_used_mb:$used,memory_total_mb:$total,
 uptime_seconds:$uptime,conn_uptime_seconds:0,firmware:($info."FW Version"//""),build_date:"",manufacturer:($info.Manufacture//"Inseego"),model:($info.Model//""),
 imei:($info.imei//""),imsi:($info.imsi//""),iccid:($info.iccid//""),phone_number:($info.mdn//""),lte_category:"",mimo:"",
 supported_lte_bands:($supported.lte//[]|map(tostring)|join(":")),supported_nsa_nr5g_bands:($supported.nr//[]|map(tostring)|join(":")),supported_sa_nr5g_bands:($supported.nr//[]|map(tostring)|join(":")),supported_nrdc_nr5g_bands:"",
 hw_lte_bands:($supported.lte//[]|map(tostring)|join(":")),hw_nsa_nr5g_bands:($supported.nr//[]|map(tostring)|join(":")),hw_sa_nr5g_bands:($supported.nr//[]|map(tostring)|join(":")),qmanager_version:"0.1.35-inseego.25",poller_tier:"active",serving_read_mono:$uptime,ca_read_mono:0},
 connectivity:{internet_available:null,status:"unknown",latency_ms:null,avg_latency_ms:null,min_latency_ms:null,max_latency_ms:null,jitter_ms:null,packet_loss_pct:0,ping_target:"",latency_history:[],history_interval_sec:4,history_size:0,during_recovery:false,last_family:""},
 watchcat:{enabled:false,state:"disabled",current_tier:0,failure_count:0,last_recovery_time:null,last_recovery_tier:null,total_recoveries:0,cooldown_remaining:0,reboots_this_hour:0},
 sim_failover:{active:false,original_slot:null,current_slot:null,switched_at:null},sim_swap:{detected:false,matching_profile_id:null,matching_profile_name:null},
 sim:{status:(if $sim."label:status is"=="SIM_READY" then "ready" else "unknown" end)},
 platform:{name:"Inseego",reference:"FX4210 2.27.1 SVN 7",carrier_aggregation_reported:false,per_antenna_reported:false,internet_probe_enabled:false,native_nr_channel:($five.channel|num),nr_channel_units_validated:false}
}
