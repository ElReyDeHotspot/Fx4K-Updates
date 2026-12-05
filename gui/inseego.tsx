"use client";
import { FormEvent, useEffect, useState } from "react";
import { authFetch } from "@/lib/auth-fetch";
import { useLogin } from "@/hooks/use-auth";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";

const API = "/cgi-bin/quecmanager/inseego.sh";
type NativeStatus = { device: Record<string, string | number>; network: Record<string, unknown>; nr: Record<string, unknown>; lte: Record<string, unknown> };
type NativeReply = { success: boolean; detail?: string; message?: string; status?: NativeStatus; unavailable?: string[]; [key: string]: unknown };
async function request(view: string, body?: object): Promise<NativeReply> {
  const r = await authFetch(`${API}?view=${view}`, body ? {method:"POST", headers:{"Content-Type":"application/json"}, body:JSON.stringify(body)} : undefined);
  const value = await r.json();
  if (!r.ok || !value.success) throw new Error(value.detail || `Request failed (${r.status})`);
  return value;
}
export const INSEEGO_ROUTES = new Set(["/cellular/apn", "/cellular/settings/apn-management", "/local-network/wifi-controls", "/local-network/manual-dns", "/monitoring/warp-wireguard", "/local-network/manual-dns", "/monitoring/warp-wireguard", "/local-network/live-traffic", "/local-network/wan-bonding", "/system-settings/reboot-recorder", "/local-network/sqm", "/local-network/wifi-wan", "/cellular/settings", "/cellular/cell-scanner", "/cellular/cell-scanner/neighbourcell-scanner", "/local-network/traffic-engine", "/monitoring/tailscale", "/monitoring/zerotier", "/dashboard", "/cellular", "/cellular/cell-locking", "/local-network/ttl-settings", "/about-device", "/system-settings", "/system-settings/device-access", "/system-settings/at-terminal", "/system-settings/ssh-terminal", "/support", "/system-settings/software-update"]);
export function InseegoNotice() {
  return <div className="mx-4 mb-4 rounded-xl bg-primary/10 p-4 text-sm"><strong>QManager for Inseego Ãƒâ€šÃ‚Â· FX4210</strong><p className="mt-1 text-muted-foreground">Native Inseego status and controls. Stock management remains available on the routerÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢s normal web page. See System settings for supported features.</p></div>;
}
export function InseegoUnavailable() {
  return <Card><CardHeader><CardTitle>Not available on this Inseego build</CardTitle><CardDescription>This Quectel feature has no validated Inseego implementation. No device command was sent.</CardDescription></CardHeader><CardContent><a className="underline" href="/dashboard/">Return to dashboard</a></CardContent></Card>;
}
export function InseegoInfo() {
  const [data,setData]=useState<NativeReply>(); const [error,setError]=useState("");
  useEffect(()=>{request("status").then(setData).catch(e=>setError(e.message));},[]);
  return <div className="grid gap-5"><Card><CardHeader><CardTitle>Inseego device</CardTitle><CardDescription>Identity and resource values come from the router. Cached identity values can update after a modem restart.</CardDescription></CardHeader><CardContent><p role="alert">{error}</p><dl className="grid gap-3 sm:grid-cols-2">{Object.entries(data?.status?.device ?? {}).filter(([key])=>["manufacturer","model","firmware","imei","iccid","uptime_seconds","cpu_usage","memory_used_mb","memory_total_mb","qmanager_version"].includes(key)).map(([key,value])=><div key={key}><dt className="text-xs text-muted-foreground">{key === "imei" ? "cached device IMEI" : key.replaceAll("_"," ")}</dt><dd className="break-all font-mono text-sm">{String(value)}</dd></div>)}</dl></CardContent></Card><Card><CardHeader><CardTitle>Supported controls</CardTitle></CardHeader><CardContent className="space-y-3 text-sm"><p>Live identity, carrier, SIM readiness, Qualcomm serving-cell and LTE carrier-aggregation information, full NR channel numbers, radio temperature, CPU, memory, band bubbles, guarded band tests, TTL / HL, Traffic Engine, Tailscale and ZeroTier.</p><p>Unported features: {data?.unavailable?.join(", ") || "loadingÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦"}.</p><p>NR secondary-carrier signal, per-antenna readings, connection uptime and Internet latency are not reported by this firmware provider. Missing readings remain unknown.</p><p>Native IMEI repair is available in System settings. The Quectel IMEI procedure stays disabled.</p><a className="underline" href="https://github.com/dr-dolomite/QManager" target="_blank" rel="noreferrer">Based on QManager v0.1.35 by DrDolomite</a></CardContent></Card></div>;
}
export function InseegoAccess() {
  const [host,setHost]=useState("192.168.1.1"); useEffect(()=>setHost(window.location.hostname),[]);
  return <Card><CardHeader><CardTitle>Device access</CardTitle><CardDescription>The stock UI, shell and this QManager page use separate passwords.</CardDescription></CardHeader><CardContent className="space-y-4 text-sm"><p>Enable SSH and change stock UI / root passwords from the desktop Inseego Offline Tool ÃƒÂ¢Ã¢â‚¬Â Ã¢â‚¬â„¢ Access / SSH.</p><p className="font-mono">ssh root@{host}</p><Button asChild><a href={`http://${host}:8080/`} target="_blank" rel="noreferrer">Open stock Inseego UI</a></Button><p>QManagerÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢s own password can be changed from the account menu. This does not change the stock UI or root password.</p></CardContent></Card>;
}
export function InseegoAT() {
  const [command,setCommand]=useState("ATI"),[output,setOutput]=useState("");
  async function send(e:FormEvent){e.preventDefault();setOutput("ReadingÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦");try{const d=await request("at",{action:"at_read",command:command.trim().toUpperCase()});setOutput(String(d.output));}catch(e){setOutput((e as Error).message);}}
  return <Card><CardHeader><CardTitle>Read-only AT terminal</CardTitle><CardDescription>Native Inseego AT transport. Query allowlist; setters and Quectel-specific commands are blocked.</CardDescription></CardHeader><CardContent className="space-y-4"><form onSubmit={send} className="flex gap-2"><Input value={command} onChange={e=>setCommand(e.target.value)}/><Button>Send query</Button></form><pre className="whitespace-pre-wrap rounded-lg bg-muted p-4 text-sm">{output}</pre><p className="text-sm text-muted-foreground">Examples: ATI, AT+CSQ, AT+CESQ, AT+COPS?, AT+CPIN?, AT+CGDCONT?.</p></CardContent></Card>;
}
export function InseegoSetup() {
  const {setup}=useLogin();const [pw,setPw]=useState(""),[confirm,setConfirm]=useState(""),[error,setError]=useState("");
  async function save(e:FormEvent){e.preventDefault();const r=await setup(pw,confirm,true);if(!r.success)setError(r.error??"Setup failed");}
  return <div className="mx-auto max-w-md p-6"><Card><CardHeader><CardTitle>QManager for Inseego</CardTitle><CardDescription>Create a password for this interface. Your stock UI and shell passwords stay separate.</CardDescription></CardHeader><CardContent><form onSubmit={save} className="space-y-4"><label className="grid gap-2">New QManager password<Input type="password" autoComplete="new-password" value={pw} onChange={e=>setPw(e.target.value)}/></label><label className="grid gap-2">Confirm password<Input type="password" autoComplete="new-password" value={confirm} onChange={e=>setConfirm(e.target.value)}/></label><p className="text-xs text-muted-foreground">At least five characters, including upper and lower case letters and a number.</p><p role="alert">{error}</p><Button>Create QManager login</Button></form></CardContent></Card></div>;
}
