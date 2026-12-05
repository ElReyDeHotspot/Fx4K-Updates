"use client";
import {useCallback,useEffect,useRef,useState} from "react";
import {authFetch} from "@/lib/auth-fetch";
import {Button} from "@/components/ui/button";
import {Input} from "@/components/ui/input";
import {Card,CardContent,CardDescription,CardHeader,CardTitle} from "@/components/ui/card";
type Disposable={dispose():void};
type Terminal={cols:number;rows:number;open(node:HTMLElement):void;loadAddon(addon:unknown):void;onData(callback:(data:string)=>void):Disposable;write(data:string|Uint8Array):void;focus():void;clear():void;scrollToBottom():void;dispose():void};
type Fit={fit():void};
declare global{interface Window{Terminal?:new(options:Record<string,unknown>)=>Terminal;FitAddon?:{FitAddon:new()=>Fit}}}
type Status={success:boolean;detail?:string;gateway_running:boolean;gateway_port:number;ssh_enabled:boolean;host:string;ssh_port:number;user:string};
let assets:Promise<void>|undefined;
function loadScript(src:string){return new Promise<void>((resolve,reject)=>{const script=document.createElement("script");script.src=src;script.onload=()=>resolve();script.onerror=()=>reject(Error("Could not load the terminal renderer. Refresh this page."));document.head.appendChild(script);});}
function loadAssets(){if(!assets)assets=(async()=>{if(!window.Terminal)await loadScript("/vendor/ssh-terminal/xterm.js?v=6.0.0");if(!window.FitAddon)await loadScript("/vendor/ssh-terminal/addon-fit.js?v=0.11.0");})();return assets;}
export default function SSHTerminal(){
 const [status,setStatus]=useState<Status>();const [ready,setReady]=useState(false);const [phase,setPhase]=useState("disconnected");const [error,setError]=useState("");const [readError,setReadError]=useState("");const [fingerprint,setFingerprint]=useState("");
 const node=useRef<HTMLDivElement>(null),password=useRef<HTMLInputElement>(null),terminal=useRef<Terminal|null>(null),socket=useRef<WebSocket|null>(null),fit=useRef<Fit|null>(null),state=useRef("disconnected");
 const changePhase=(next:string)=>{state.current=next;setPhase(next);};
 const resize=()=>{try{fit.current?.fit();const t=terminal.current,ws=socket.current;if(t&&ws?.readyState===WebSocket.OPEN&&state.current==="connected")ws.send(JSON.stringify({type:"resize",cols:Math.max(2,Math.min(500,t.cols)),rows:Math.max(2,Math.min(200,t.rows))}));}catch{/* A hidden pane is fitted again when it becomes visible. */}};
 const refresh=useCallback(async()=>{const r=await authFetch("/cgi-bin/quecmanager/system/ssh_terminal.sh",{cache:"no-store"});const v:Status=await r.json();if(!r.ok||!v.success)throw Error(v.detail||"Could not read SSH status.");setStatus(v);setReadError("");},[]);
 useEffect(()=>{let active=true;const read=()=>void refresh().catch(e=>{if(active)setReadError(e.message);});read();const timer=setInterval(read,5000);return()=>{active=false;clearInterval(timer);};},[refresh]);
 useEffect(()=>{let disposed=false;let observer:ResizeObserver|undefined;let input:Disposable|undefined;
  void loadAssets().then(()=>{if(disposed||!node.current||!window.Terminal||!window.FitAddon)return;const t=new window.Terminal({cursorBlink:true,fontSize:14,fontFamily:"Consolas, 'Liberation Mono', monospace",scrollback:5000,theme:{background:"#0b1120",foreground:"#e5e7eb",cursor:"#67e8f9"}});const addon=new window.FitAddon.FitAddon();t.loadAddon(addon);t.open(node.current);terminal.current=t;fit.current=addon;
   input=t.onData(data=>{const ws=socket.current;if(state.current!=="connected"||ws?.readyState!==WebSocket.OPEN)return;const bytes=new TextEncoder().encode(data);for(let i=0;i<bytes.length;i+=4096)ws.send(bytes.slice(i,i+4096));});observer=new ResizeObserver(resize);observer.observe(node.current);resize();t.write("Connect using this router’s root SSH password.\r\n");setReady(true);
  }).catch(e=>{if(!disposed)setError(e.message);});
  return()=>{disposed=true;observer?.disconnect();input?.dispose();const ws=socket.current;socket.current=null;ws?.close();terminal.current?.dispose();terminal.current=null;fit.current=null;};
 },[]);
 function connect(){
  if(!status||!ready||state.current==="connecting"||state.current==="connected")return;
  setError("");setFingerprint("");changePhase("connecting");let secret=password.current?.value||"";if(password.current)password.current.value="";
  const endpoint=new URL(window.location.href);endpoint.protocol=endpoint.protocol==="https:"?"wss:":"ws:";endpoint.port=String(status.gateway_port);endpoint.pathname="/ssh";endpoint.search="";endpoint.hash="";endpoint.username="";endpoint.password="";
  const ws=new WebSocket(endpoint.toString());socket.current=ws;ws.binaryType="arraybuffer";
  ws.onopen=()=>{if(socket.current!==ws){secret="";ws.close();return;}const t=terminal.current;ws.send(JSON.stringify({type:"auth",password:secret,cols:Math.max(2,Math.min(500,t?.cols||80)),rows:Math.max(2,Math.min(200,t?.rows||24))}));secret="";};
  ws.onmessage=event=>{if(socket.current!==ws)return;if(event.data instanceof ArrayBuffer){terminal.current?.write(new Uint8Array(event.data));return;}try{const message=JSON.parse(event.data);if(message.type==="connected"){changePhase("connected");setFingerprint(message.fingerprint||"");terminal.current?.write("\r\n");resize();terminal.current?.focus();}else if(message.type==="error"){setError(message.message||"SSH connection failed.");}else if(message.type==="closed"){terminal.current?.write("\r\n[SSH session ended]\r\n");}}catch{setError("The terminal returned an invalid response.");ws.close();}};
  ws.onerror=()=>{if(socket.current===ws)setError("Terminal connection failed. Check your QManager login and SSH service, then reconnect.");};
  ws.onclose=()=>{secret="";if(socket.current===ws){socket.current=null;changePhase("disconnected");}};
 }
 function disconnect(){const ws=socket.current;socket.current=null;ws?.close(1000,"Disconnected by user");changePhase("disconnected");terminal.current?.write("\r\n[Disconnected]\r\n");}
 const connected=phase==="connected",working=phase==="connecting",canConnect=ready&&status?.gateway_running&&status?.ssh_enabled;
 return <div className="flex w-full min-w-0 max-w-full flex-col gap-5 p-2"><link rel="stylesheet" href="/vendor/ssh-terminal/xterm.css?v=6.0.0"/><h1 className="text-2xl font-semibold">SSH Terminal</h1><p className="text-sm text-muted-foreground">Interactive SSH access to this router. Use your existing root SSH login.</p>
  {(error||readError)&&<p role="alert" className="rounded-lg border border-destructive/30 p-3 text-sm text-destructive">{error||readError}</p>}
  <Card><CardHeader><CardTitle>SSH connection</CardTitle><CardDescription>The root SSH password may differ from the QManager password. QManager does not save the password or terminal transcript.</CardDescription></CardHeader><CardContent className="space-y-4">
   <div className="flex flex-wrap items-center justify-between gap-3"><p className="font-mono text-sm">{status?`${status.user}@${status.host}:${status.ssh_port}`:"Reading SSH status…"}</p><p role="status" aria-live="polite" className="text-sm font-medium">{connected?"Connected":working?"Authenticating…":"Disconnected"}</p></div>
   <form className="flex flex-col gap-3 sm:flex-row" onSubmit={e=>{e.preventDefault();connect();}}><Input ref={password} type="password" name="ssh-root-password" autoComplete="current-password" aria-label="Root SSH password" placeholder="Root SSH password" maxLength={256} disabled={connected||working}/><Button type="submit" disabled={!canConnect||connected||working}>Connect SSH</Button><Button type="button" variant="outline" disabled={!connected&&!working} onClick={disconnect}>Disconnect</Button></form>
   {status&&!status.ssh_enabled&&<p className="text-sm text-muted-foreground">SSH is not enabled. Enable it using the Inseego Offline Tool’s Access / SSH controls, then refresh.</p>}
   {status&&!status.gateway_running&&<p className="text-sm text-muted-foreground">The terminal gateway is unavailable. Refresh after the QManager service finishes starting.</p>}
   {!!fingerprint&&<p className="break-all font-mono text-xs text-muted-foreground">Verified SSH host key: {fingerprint}</p>}
  </CardContent></Card>
  <Card><CardHeader><div className="flex flex-wrap items-center justify-between gap-3"><CardTitle>Terminal</CardTitle><div className="flex flex-wrap gap-2"><Button variant="outline" size="sm" disabled={!connected} onClick={()=>socket.current?.send(new Uint8Array([3]))}>Ctrl+C</Button><Button variant="outline" size="sm" disabled={!ready} onClick={()=>{terminal.current?.scrollToBottom();terminal.current?.focus();}}>Scroll to bottom</Button><Button variant="outline" size="sm" disabled={!ready} onClick={()=>terminal.current?.clear()}>Clear screen</Button></div></div></CardHeader><CardContent><div className="min-h-96 overflow-hidden rounded-lg bg-[#0b1120] p-3" style={{height:"60vh",maxHeight:800,contain:"inline-size"}}><div ref={node} role="application" aria-label="SSH terminal" className="h-full min-h-0 min-w-0 w-full overflow-hidden" /></div><p className="mt-3 text-xs text-muted-foreground">Scroll inside the terminal to review output, or use Scroll to bottom to return to the prompt. Disconnect or leave this page to close the SSH session. Use a trusted LAN or VPN connection.</p></CardContent></Card>
 </div>;
}
