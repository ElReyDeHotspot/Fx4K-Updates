"use client";
import {useCallback,useEffect,useRef,useState} from "react";
import {authFetch} from "@/lib/auth-fetch";
import {MonitoringPageHeader} from "@/components/monitoring/page-header";
import {Button} from "@/components/ui/button";
import {Input} from "@/components/ui/input";
import {Switch} from "@/components/ui/switch";
import {Card,CardContent,CardDescription,CardHeader,CardTitle} from "@/components/ui/card";
import {AlertDialog,AlertDialogCancel,AlertDialogContent,AlertDialogDescription,AlertDialogFooter,AlertDialogHeader,AlertDialogTitle} from "@/components/ui/alert-dialog";

type Permissions={allowManaged:boolean;allowGlobal:boolean;allowDefault:boolean;allowDNS:boolean};
type Network=Permissions&{id:string;name:string;status:string;portDeviceName:string;assignedAddresses:string[]};
type Reply={success:boolean;detail?:string;installed:boolean;daemon_running:boolean;readable:boolean;boot_enabled:boolean;boot_startup?:{phase?:string;message?:string};available_version:string;version:string|null;node_id:string|null;online:boolean|null;networks:Network[];networks_known:boolean;peers:{address:string;role:string;latency:number;direct:boolean}[];web_addresses:{address:string;family:string}[];web_port:number};
type Action=(action:string,args?:Record<string,unknown>)=>Promise<void>;
const endpoint="/cgi-bin/quecmanager/vpn/zerotier.sh";
const flags=(n:Network):Permissions=>({allowManaged:n.allowManaged,allowGlobal:n.allowGlobal,allowDefault:n.allowDefault,allowDNS:n.allowDNS});
const networkState=(s:string)=>({OK:"Connected",ACCESS_DENIED:"Authorization required",REQUESTING_CONFIGURATION:"Requesting configuration",NOT_FOUND:"Network not found",PORT_ERROR:"Interface error",CLIENT_TOO_OLD:"Client update required"}[s]||s.replaceAll("_"," "));
const permissions:[keyof Permissions,string,string][]=[
 ["allowManaged","Managed addresses and routes","Accept private network addresses and routes."],
 ["allowGlobal","Public addresses and routes","Accept public network addresses and routes."],
 ["allowDefault","Default route","Use this network for the router’s Internet traffic."],
 ["allowDNS","Network DNS","Use DNS settings supplied by this network."],
];
function NetworkCard({network,busy,act,confirm}:{network:Network;busy:boolean;act:Action;confirm:(action:string,args:Record<string,unknown>,title:string,message:string)=>void}){
 const [draft,setDraft]=useState<Permissions>(()=>flags(network));
 useEffect(()=>setDraft(flags(network)),[network.allowManaged,network.allowGlobal,network.allowDefault,network.allowDNS]);
 const changed=JSON.stringify(draft)!==JSON.stringify(flags(network));
 const save=()=>{const args={network_id:network.id,settings:draft};if(draft.allowDefault&&!network.allowDefault)confirm("settings",args,"Use the ZeroTier default route?","This can redirect the router’s Internet traffic and disconnect your current management connection.");else void act("settings",args);};
 return <Card><CardHeader><div className="flex flex-wrap items-start justify-between gap-3"><div><CardTitle>{network.name||"ZeroTier network"}</CardTitle><CardDescription className="mt-1 font-mono">{network.id}</CardDescription></div><span className="rounded-full border px-3 py-1 text-xs font-medium">{networkState(network.status)}</span></div></CardHeader><CardContent className="space-y-5">
  {network.status==="ACCESS_DENIED"&&<p className="text-sm">Authorize this node in <a className="underline" href="https://central.zerotier.com/" target="_blank" rel="noreferrer">ZeroTier Central</a>. Joining requests membership; it does not authorize the device.</p>}
  <div><p className="text-xs text-muted-foreground">Assigned addresses</p><p className="mt-1 break-all font-mono text-sm">{network.assignedAddresses?.join(" · ")||"No address assigned yet"}</p></div>
  <details><summary className="cursor-pointer text-sm font-medium">Network permissions</summary><div className="mt-4 space-y-4">{permissions.map(([key,label,description])=><label key={key} className="flex items-start gap-3"><input type="checkbox" aria-label={`${label} ${network.id}`} checked={draft[key]} disabled={busy} onChange={e=>setDraft({...draft,[key]:e.target.checked})} className="mt-1"/><span><span className="text-sm font-medium">{label}</span><span className="block text-xs text-muted-foreground">{description}</span></span></label>)}<Button disabled={busy||!changed} onClick={save}>Save permissions</Button></div></details>
  <Button variant="outline" disabled={busy} onClick={()=>confirm("leave",{network_id:network.id},"Leave this network?","Access through this ZeroTier network will disconnect. You can join it again using the network ID.")}>Leave network</Button>
 </CardContent></Card>;
}
export default function ZeroTier(){
 const [data,setData]=useState<Reply>();const [network,setNetwork]=useState("");const [busy,setBusy]=useState(false);const [error,setError]=useState("");const [notice,setNotice]=useState("");
 const [pending,setPending]=useState<{action:string;args:Record<string,unknown>;title:string;message:string}|null>(null);
 const [readError,setReadError]=useState("");
 const sequence=useRef(0),working=useRef(false),alive=useRef(true);
 const refresh=useCallback(async()=>{if(working.current)return;const id=++sequence.current;const r=await authFetch(endpoint,{cache:"no-store"});const v:Reply=await r.json();if(!r.ok||!v.success)throw Error(v.detail||"Could not read ZeroTier status.");if(alive.current&&id===sequence.current){setData(v);setReadError("");}},[]);
 useEffect(()=>{alive.current=true;const read=()=>void refresh().catch(e=>{if(alive.current)setReadError(e.message);});read();const timer=setInterval(read,5000);return()=>{alive.current=false;clearInterval(timer);};},[refresh]);
 const act:Action=async(action,args={})=>{working.current=true;sequence.current++;setBusy(true);setError("");setNotice("");setPending(null);try{const r=await authFetch(endpoint,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({action,confirmed:true,...args})});const v:Reply=await r.json();if(!r.ok||!v.success)throw Error(v.detail||"The ZeroTier action did not complete. Refresh its status.");setData(v);setReadError("");if(action==="join"){setNetwork("");setNotice("Membership requested. Authorize this node in ZeroTier Central if required.");}else setNotice(action==="boot"?"Startup preference saved.":"ZeroTier status refreshed.");}catch(e){setError((e as Error).message);}finally{working.current=false;setBusy(false);}};
 const confirm=(action:string,args:Record<string,unknown>,title:string,message:string)=>setPending({action,args,title,message});
 const state=busy?"Applying changes…":!data?"Reading status…":!data.installed?"Not installed":!data.daemon_running?"Service stopped":!data.readable?"Service starting or unavailable":data.online?"Online":"Connecting to ZeroTier";
 return <div className="flex flex-col gap-6 p-2"><MonitoringPageHeader title="ZeroTier" description="Connect this router to a ZeroTier virtual network." actions={<Button variant="outline" disabled={busy} onClick={()=>void refresh().catch(e=>setReadError(e.message))}>Refresh</Button>}/>
  {(error||readError)&&<p role="alert" className="rounded-lg border border-destructive/30 p-3 text-sm text-destructive">{error||readError}</p>}{notice&&<p role="status" className="text-sm text-muted-foreground">{notice}</p>}
  <Card><CardHeader><CardTitle>ZeroTier connection</CardTitle><CardDescription>Install the bundled client, then join your network using its 16-digit network ID.</CardDescription></CardHeader><CardContent className="space-y-5">
   <div role="status" className="rounded-xl border p-4"><p className="font-semibold">{state}</p><dl className="mt-3 grid gap-3 text-sm sm:grid-cols-2"><div><dt className="text-xs text-muted-foreground">Node ID</dt><dd className="mt-1 font-mono">{data?.node_id||"—"}</dd></div><div><dt className="text-xs text-muted-foreground">Client version</dt><dd className="mt-1 font-mono">{data?.version||data?.available_version||"—"}</dd></div></dl></div>
   {data&&!data.installed?<Button disabled={busy} onClick={()=>void act("install")}>Install and start ZeroTier</Button>:data?.installed&&<div className="flex flex-wrap gap-3">{data.daemon_running?<Button variant="outline" disabled={busy} onClick={()=>confirm("stop",{},"Stop ZeroTier?","All ZeroTier connections will disconnect. Saved network memberships and your startup preference are retained.")}>Stop ZeroTier</Button>:<Button disabled={busy} onClick={()=>void act("start")}>Start ZeroTier</Button>}</div>}
   {data?.installed&&<div className="flex items-center justify-between gap-4"><div><label htmlFor="zerotier-boot" className="text-sm font-medium">Start on boot</label><p className="text-xs text-muted-foreground">Reconnect saved networks after the router starts.</p></div><Switch id="zerotier-boot" aria-label="Start ZeroTier on boot" checked={data.boot_enabled} disabled={busy} onCheckedChange={enabled=>void act("boot",{enabled})}/></div>}
   {data?.boot_enabled&&(data.boot_startup?.phase==="waiting"||data.boot_startup?.phase==="failed")&&<p role={data.boot_startup.phase==="failed"?"alert":"status"} className="text-sm text-muted-foreground">{data.boot_startup.message}</p>}
   {!!data?.web_addresses.length&&<div><p className="text-xs text-muted-foreground">QManager over ZeroTier</p><ul className="mt-2 space-y-1 text-sm">{data.web_addresses.map(a=>{const host=a.family==="inet6"?`[${a.address}]`:a.address;const url=`http://${host}${data.web_port===80?"":`:${data.web_port}`}/`;return <li key={host}><a href={url} className="break-all font-mono underline">{url}</a></li>;})}</ul></div>}
  </CardContent></Card>
  {data?.installed&&<><Card><CardHeader><CardTitle>Join a network</CardTitle><CardDescription>New networks allow managed private addresses and routes. Default routes, public routes and network DNS start disabled.</CardDescription></CardHeader><CardContent><form className="flex flex-col gap-3 sm:flex-row" onSubmit={e=>{e.preventDefault();void act("join",{network_id:network.trim()});}}><Input aria-label="ZeroTier network ID" placeholder="16-digit network ID" autoComplete="off" spellCheck={false} maxLength={16} value={network} onChange={e=>setNetwork(e.target.value)} disabled={busy}/><Button type="submit" disabled={busy||!data.readable||!/^[0-9a-fA-F]{16}$/.test(network.trim())}>Join network</Button></form><p className="mt-3 text-xs text-muted-foreground">For private networks, authorize the Node ID above in <a className="underline" href="https://central.zerotier.com/" target="_blank" rel="noreferrer">ZeroTier Central</a>.</p></CardContent></Card>
   {!data.networks_known?<p className="text-sm text-muted-foreground">Start ZeroTier and wait for its local service to read network memberships.</p>:data.networks.length===0?<p className="text-sm text-muted-foreground">No networks joined.</p>:<div className="grid gap-5 lg:grid-cols-2">{data.networks.map(n=><NetworkCard key={n.id} network={n} busy={busy} act={act} confirm={confirm}/>)}</div>}
   {!!data.peers.length&&<Card><CardHeader><CardTitle>Peers</CardTitle></CardHeader><CardContent className="overflow-x-auto"><table className="w-full text-left text-sm"><thead><tr>{["Node","Role","Path","Latency"].map(x=><th key={x} className="p-2 font-medium">{x}</th>)}</tr></thead><tbody>{data.peers.map(p=><tr key={p.address} className="border-t"><td className="p-2 font-mono">{p.address}</td><td className="p-2">{p.role}</td><td className="p-2">{p.direct?"Direct":"Relay / unknown"}</td><td className="p-2">{p.latency>=0?`${p.latency} ms`:"—"}</td></tr>)}</tbody></table></CardContent></Card>}
  </>}
  <AlertDialog open={!!pending} onOpenChange={open=>{if(!open)setPending(null);}}><AlertDialogContent><AlertDialogHeader><AlertDialogTitle>{pending?.title}</AlertDialogTitle><AlertDialogDescription>{pending?.message}</AlertDialogDescription></AlertDialogHeader><AlertDialogFooter><AlertDialogCancel>Cancel</AlertDialogCancel><Button onClick={()=>{if(pending)void act(pending.action,pending.args);}}>Confirm</Button></AlertDialogFooter></AlertDialogContent></AlertDialog>
 </div>;
}
