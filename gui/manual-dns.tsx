"use client";
import {useCallback,useEffect,useState} from "react";
import Link from "next/link";
import {authFetch} from "@/lib/auth-fetch";
import {Card,CardHeader,CardTitle,CardDescription,CardContent} from "@/components/ui/card";
import {Button} from "@/components/ui/button";
import {Input} from "@/components/ui/input";
type Config={schema:number;mode:string;ipv4:string[];ipv6:string[];redirect:boolean};
type Preset={id:string;name:string;ipv4:string[];ipv6:string[]};
type Data={config:Config;effective:Config;presets:Preset[];carrier_servers:string[];vpn_dns_active:boolean;capable:boolean;job?:{phase:string;message:string}};
const API="/cgi-bin/quecmanager/network/manual_dns.sh";
async function api(body?:object){const r=await authFetch(API,body?{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(body)}:undefined);const d=await r.json();if(!r.ok||!d.success)throw new Error(d.detail||"DNS request failed");return d;}
const list=(s:string)=>s.split(/[\s,]+/).filter(Boolean);
export default function ManualDNS(){
 const [data,setData]=useState<Data>(),[mode,setMode]=useState("carrier"),[ipv4,set4]=useState(""),[ipv6,set6]=useState(""),[redirect,setRedirect]=useState(true),[dirty,setDirty]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState(""),[checks,setChecks]=useState<{server:string;ok:boolean;milliseconds:number}[]>([]);
 const refresh=useCallback(async()=>{try{setData(await api());}catch(e){setError((e as Error).message);}},[]);
 useEffect(()=>{void refresh();const t=setInterval(refresh,4000);return()=>clearInterval(t);},[refresh]);
 useEffect(()=>{if(data&&!dirty){setMode(data.config.mode);set4(data.config.ipv4.join(", "));set6(data.config.ipv6.join(", "));setRedirect(data.config.redirect);}},[data,dirty]);
 function choose(value:string){setDirty(true);setMode(value);setChecks([]);if(value==="carrier"){set4("");set6("");setRedirect(false);}else{const p=data?.presets.find(p=>p.id===value);if(p){set4(p.ipv4.join(", "));set6(p.ipv6.join(", "));}setRedirect(true);}}
 const config={schema:1,mode,ipv4:list(ipv4),ipv6:list(ipv6),redirect};
 const working=busy||["starting","applying"].includes(data?.job?.phase||"");
 async function run(action:string){setBusy(true);setError("");try{const d=await api({action,config,confirmed:true});if(action==="test")setChecks(d.checks);else{setData(d);setDirty(true);}}catch(e){setError((e as Error).message);}finally{setBusy(false);}}
 return <div className="grid gap-5"><Card><CardHeader><CardTitle>Manual DNS</CardTitle><CardDescription>Use carrier DNS, a popular provider or your own IPv4 and IPv6 resolvers. Changes apply to the router and its LAN DNS service.</CardDescription></CardHeader><CardContent className="space-y-5">
 <div className="grid gap-4 sm:grid-cols-2"><div className="rounded-lg bg-muted p-4"><p className="text-sm text-muted-foreground">Saved selection</p><p>{data?.config.mode||"Loading"}</p></div><div className="rounded-lg bg-muted p-4"><p className="text-sm text-muted-foreground">Effective DNS {data?.vpn_dns_active?"(VPN override)":""}</p><p className="break-all font-mono text-sm">{data?.effective.mode==="carrier"?data.carrier_servers.join(", "):[...(data?.effective.ipv4||[]),...(data?.effective.ipv6||[])].join(", ")||"Unknown"}</p></div></div>
 {data?.vpn_dns_active&&<p className="rounded-lg bg-primary/10 p-3 text-sm">The active VPN is supplying DNS. Your saved selection resumes when that VPN stops.</p>}
 <label className="grid gap-2 text-sm">DNS provider<select aria-label="DNS provider" className="h-10 rounded-md border bg-background px-3" value={mode} onChange={e=>choose(e.target.value)} disabled={working}><option value="carrier">Carrier / automatic</option>{data?.presets.map(p=><option key={p.id} value={p.id}>{p.name}</option>)}<option value="manual">Manual IPv4 / IPv6</option></select></label>
 <div className="grid gap-4 sm:grid-cols-2"><label className="grid gap-2 text-sm">IPv4 DNS<Input aria-label="IPv4 DNS" value={ipv4} disabled={mode!=="manual"||working} placeholder="1.1.1.1, 1.0.0.1" onChange={e=>{set4(e.target.value);setDirty(true);setChecks([]);}}/></label><label className="grid gap-2 text-sm">IPv6 DNS<Input aria-label="IPv6 DNS" value={ipv6} disabled={mode!=="manual"||working} placeholder="2606:4700:4700::1111" onChange={e=>{set6(e.target.value);setDirty(true);setChecks([]);}}/></label></div>
 <label className="flex items-start gap-3 text-sm"><input type="checkbox" checked={redirect} disabled={mode==="carrier"||working} onChange={e=>{setRedirect(e.target.checked);setDirty(true);}}/><span>Redirect LAN plain DNS to this router, including IPv6 clients with carrier-advertised DNS. Encrypted DNS (DoH/DoT) keeps its own resolver.</span></label>
 <p className="text-sm text-muted-foreground">Comma-separated IP addresses only. DNS filtering from your block list stays active. Test checks example.com through each selected resolver from the router.</p>
 <div className="flex flex-wrap gap-3"><Button variant="outline" disabled={working||!data?.capable} onClick={()=>run("test")}>Test DNS</Button><Button disabled={working||!data?.capable} onClick={()=>run("apply")}>{working?"Applying...":"Apply DNS"}</Button><Button variant="ghost" disabled={working} onClick={()=>{setDirty(false);setChecks([]);void refresh();}}>Reload saved</Button></div>
 {error&&<p role="alert" className="text-destructive">{error}</p>}<p role="status" className="text-sm">{data?.job?.message}</p>
 {checks.length>0&&<ul className="space-y-2 text-sm">{checks.map(c=><li key={c.server} className="break-all font-mono">{c.server}: {c.ok?`Answered in ${c.milliseconds} ms`:"No answer"}</li>)}</ul>}
 </CardContent></Card><Card><CardHeader><CardTitle>WARP+ and WireGuard</CardTitle><CardDescription>Optional VPN tools with client connections and a remote-access server.</CardDescription></CardHeader><CardContent className="space-y-3 text-sm"><p>Install the userspace WireGuard engine only if you need it. Connect an existing WARP+ subscription, register free WARP after accepting Cloudflare terms, or import a WireGuard / WARP profile.</p><Button asChild><Link href="/monitoring/warp-wireguard/">Open WARP / WireGuard</Link></Button></CardContent></Card></div>;
}
