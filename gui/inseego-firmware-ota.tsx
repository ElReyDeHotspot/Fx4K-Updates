"use client";
import {useCallback,useEffect,useState} from "react";
import {authFetch} from "@/lib/auth-fetch";
import {Button} from "@/components/ui/button";
import {Switch} from "@/components/ui/switch";
import {Card,CardContent,CardDescription,CardHeader,CardTitle} from "@/components/ui/card";
import {AlertDialog,AlertDialogCancel,AlertDialogContent,AlertDialogDescription,AlertDialogFooter,AlertDialogHeader,AlertDialogTitle} from "@/components/ui/alert-dialog";
const endpoint="/cgi-bin/quecmanager/system/firmware_ota.sh";
type Reply={success:boolean;detail?:string;capable:boolean;desired_block:boolean;enabled:boolean;blocked:boolean;config_redirected:boolean;persistent:boolean;updater_running:boolean;disabled_address:string;job:{phase?:string;message?:string;action?:string}};
export default function InseegoFirmwareOTA(){
 const [data,setData]=useState<Reply>();const [error,setError]=useState("");const [sending,setSending]=useState(false);const [allow,setAllow]=useState(false);
 const refresh=useCallback(async()=>{const response=await authFetch(endpoint,{cache:"no-store"});const value:Reply=await response.json();if(!response.ok||!value.success)throw Error(value.detail||"Could not read firmware OTA settings.");setData(value);},[]);
 useEffect(()=>{let active=true;const poll=()=>void refresh().catch(e=>{if(active)setError(e.message);});poll();const timer=setInterval(poll,4000);return()=>{active=false;clearInterval(timer);};},[refresh]);
 const busy=sending||["starting","running"].includes(data?.job.phase||"");
 async function change(action:"block"|"allow"){
  setSending(true);setAllow(false);setError("");try{const response=await authFetch(endpoint,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({action,confirmed:true})});const value:Reply=await response.json();if(!response.ok||!value.success)throw Error(value.detail||"Firmware OTA control failed.");setData(value);}catch(e){setError((e as Error).message);}finally{setSending(false);}
 }
 return <Card><CardHeader><CardTitle>Inseego Router Firmware Updates (OTA)</CardTitle><CardDescription>Inseego firmware OTA is OFF by default. This controls Inseego router firmware, not QManager software. ON restores the firmware update addresses; OFF redirects them locally and disables polling.</CardDescription></CardHeader><CardContent className="space-y-4">
  <div className="flex items-center justify-between gap-4"><label htmlFor="firmware-ota-enabled" className="font-medium">Inseego firmware OTA</label><Switch id="firmware-ota-enabled" aria-label="Inseego firmware OTA" checked={data?!data.desired_block:false} disabled={!data?.capable||busy} onCheckedChange={checked=>checked?setAllow(true):void change("block")}/></div>
  <div role="status" aria-live="polite" className="rounded-lg border p-3"><p className="font-medium">{busy?"Applying OTA settings…":data?.blocked?"OTA OFF":data?.enabled?"OTA ON":data?"OTA settings need attention":"Reading OTA settings…"}</p><p className="mt-1 text-sm text-muted-foreground">{data?.blocked?"All configured production, test and node-update addresses are redirected. Protection returns automatically after reboot.":data?.job.message||"The original OTA server addresses are available when this switch is ON."}</p></div>
  <div className="space-y-2 text-sm"><p className="text-muted-foreground">Effective destination</p><p className="break-all font-mono">{data?.blocked?data.disabled_address:data?.enabled?"Original firmware OTA servers":"Not verified"}</p><details><summary className="cursor-pointer">Original OTA addresses</summary><div className="mt-2 space-y-1 break-all font-mono text-xs"><p>https://fota.production.nvtl.mifiupdates.com</p><p>https://fota.test.nvtl.mifiupdates.com</p></div></details></div>
  {error&&<p role="alert" className="text-sm text-destructive">{error}</p>}
  {data?.job.phase==="failed"&&<p role="alert" className="text-sm text-destructive">{data.job.message}</p>}
  {data&&!data.capable&&<p className="text-sm text-muted-foreground">This control requires the validated FX4210 firmware and a recognized OTA server configuration.</p>}
  {data?.desired_block&&!data.blocked&&!busy&&<Button disabled={!data.capable} onClick={()=>void change("block")}>Retry OTA OFF</Button>}
  <p className="text-xs text-muted-foreground">The updater reloads when this setting changes. Your original addresses and polling setting are saved privately for restoration. A firmware download or installation must finish before the setting can change.</p>
  <AlertDialog open={allow} onOpenChange={setAllow}><AlertDialogContent><AlertDialogHeader><AlertDialogTitle>Turn Inseego firmware OTA ON?</AlertDialogTitle><AlertDialogDescription>This restores Inseego firmware update addresses and the saved polling setting. Inseego firmware checks, downloads and installation may resume. QManager software updates are controlled separately.</AlertDialogDescription></AlertDialogHeader><AlertDialogFooter><AlertDialogCancel>Keep OTA OFF</AlertDialogCancel><Button onClick={()=>void change("allow")}>Turn OTA ON</Button></AlertDialogFooter></AlertDialogContent></AlertDialog>
 </CardContent></Card>;
}
