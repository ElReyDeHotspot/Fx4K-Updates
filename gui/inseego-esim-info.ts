export type InfoRow = { label: string; value: string };
export type EsimProfile = { profile_id: number; name?: string; state?: string | number; iccid?: string; iccid_suffix?: string; provider?: string };
const object = (v: unknown): Record<string, unknown> => v !== null && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {};
const string = (v: unknown): string | undefined => typeof v === "string" && v.trim() ? v.trim() : undefined;
const key = (s: string) => s.toLowerCase().replace(/[^a-z0-9]/g, "");
function find(value: unknown, names: string[], depth=0): unknown {
  if (!value || typeof value !== "object" || depth>10) return undefined;
  for (const [name,v] of Object.entries(value)) if (names.includes(key(name)) && v != null) return v;
  for (const v of Object.values(value)) { const found=find(v,names,depth+1); if(found!==undefined)return found; }
  return undefined;
}
export function euiccSummary(value: unknown) {
  const eid=string(find(value,["eid","euicceid"]));
  const ready=find(value,["isdrdirectready"]);
  return {eid:eid && /^\d{32}$/.test(eid) ? eid : undefined,
    readiness:ready===true ? "Ready" : ready===false ? "Not ready" : "Not yet read"};
}
export function profilesIn(value: unknown): EsimProfile[] {
  const found=new Map<number,EsimProfile>();
  const walk=(item:unknown,depth:number) => {
    if(!item||typeof item!=="object"||depth>12)return;
    const r=object(item);const id=Number(r.profile_id);
    if(Number.isInteger(id)&&id>0&&id<=65535)found.set(id,{
      profile_id:id,name:string(r.name)||string(r.profile_name)||string(r.nickname),
      state:typeof r.state==="string"||typeof r.state==="number"?r.state:typeof r.profile_state==="string"||typeof r.profile_state==="number"?r.profile_state:undefined,
      iccid:string(r.iccid),iccid_suffix:string(r.iccid_suffix),provider:string(r.service_provider_name)||string(r.provider)||string(r.spn),
    });
    Object.values(item).forEach(v=>walk(v,depth+1));
  };walk(value,0);return [...found.values()];
}
export function profileState(value: EsimProfile["state"]): string {
  // Unknown numeric enums are preserved rather than guessed as enabled.
  if(typeof value==="string") {const s=value.toLowerCase();if(s==="enabled"||s==="active")return "Enabled";if(s==="disabled"||s==="inactive")return "Disabled";return value;}
  return typeof value==="number" ? `Reported state ${value}` : "Not reported";
}
export function nativeFields(value: unknown): Record<string,string> {
  if(typeof value!=="string")return {};
  return Object.fromEntries(value.split(/\r?\n/).flatMap(line=>{
    const m=line.match(/^\s*([^:\[\]]+):\s*\[(.*)\]\s*(?:\([^)]*\))?\s*$/);
    return m&&m[2].trim()?[[key(m[1]),m[2].trim()]]:[];
  }));
}
export function modemSummary(value: unknown) {
  const modem=object(value),identity=nativeFields(modem.identity),signal=nativeFields(modem.signal),service=nativeFields(modem.service);
  const radio=object(modem.radio),nr=object(radio.nr),lte=object(radio.lte);
  const technology=string(radio.type)||(signal.tech==="15"||service.service==="15"?"5G NR":signal.tech==="8"?"LTE":undefined);
  const cellular=technology?.includes("5G")?nr:lte;
  const display=(v:unknown,unit="")=>typeof v==="number"&&Number.isFinite(v)?`${v}${unit}`:string(v)?`${string(v)}${unit}`:"Not reported";
  const metric=(v:unknown,lo:number,hi:number,unit:string)=>{const n=typeof v==="number"?v:typeof v==="string"?Number(v):NaN;return Number.isFinite(n)&&n>=lo&&n<=hi?`${n}${unit}`:"Not reported";};
  const slot=modem.active_slot===1||modem.active_slot===2?modem.active_slot:undefined;
  return {slot,identity:[
    {label:"Active slot",value:slot?`Slot${slot}`:"Not reported"},
    {label:"Active SIM ICCID",value:identity.iccid||"Not reported"},
    {label:"IMSI",value:identity.imsi||"Not reported"},
    {label:"Phone number",value:identity.mdn||"Not reported"},
    {label:"IMEI",value:identity.imei||"Not reported"},
    {label:"Model",value:identity.model||"Not reported"},
    {label:"Firmware",value:identity.fwversion||"Not reported"},
  ],network:[
    {label:"Carrier",value:signal.opername||"Not reported"},
    {label:"Network",value:technology||"Not reported"},
    {label:"Roaming",value:service.roam==="0"?"Off":service.roam==="1"?"On":"Not reported"},
    {label:"Band",value:string(cellular.band)||(Number(signal.band)>0&&technology?`${technology.includes("5G")?"N":"B"}${signal.band}`:"Not reported")},
    {label:"Channel bandwidth",value:metric(cellular.bandwidth??signal.bandwidth,1,400," MHz")},
    // Inseego's native NR channel may be truncated to 16 bits. Use the validated provider only.
    {label:technology?.includes("5G")?"NR-ARFCN":"EARFCN",value:display(cellular.arfcn??cellular.earfcn)},
    {label:"PCI",value:display(cellular.pci??signal.pci)},
    {label:"RSRP",value:metric(cellular.rsrp??signal.rsrp,-156,-31," dBm")},
    {label:"RSRQ",value:metric(cellular.rsrq??signal.rsrq,-43,20," dB")},
    {label:"SNR",value:metric(signal.snr,-40,60," dB")},
    {label:"Cellular interface",value:[string(modem.ipv4_interface),string(modem.ipv6_interface)].filter((v,i,a)=>v&&a.indexOf(v)===i).join(", ")||"Not reported"},
    {label:"IPv4",value:string(modem.ipv4)||"Not reported"},
    {label:"IPv6",value:string(modem.ipv6)||"Not reported"},
  ] as InfoRow[]};
}
