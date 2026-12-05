"use client";
import {useCallback,useEffect,useRef,useState} from "react";
import {authFetch} from "@/lib/auth-fetch";
export function useOEMSettings(endpoint:string){
 const [data,setData]=useState<any>(),[busy,setBusy]=useState(false),[error,setError]=useState(""),[message,setMessage]=useState("");
 const alive=useRef(true),timer=useRef<ReturnType<typeof setTimeout>|undefined>(undefined);
 const request=useCallback(async(body?:object,job=false)=>{const r=await authFetch(endpoint+(job?"?job=1":""),body?{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({confirmed:true,request:body})}:undefined);const d=await r.json();if(!r.ok||!d.success)throw new Error(d.detail||"Could not read OEM settings.");return d;},[endpoint]);
 const refresh=useCallback(async()=>{setError("");try{const d=await request();if(alive.current)setData(d);return d;}catch(e){if(alive.current)setError((e as Error).message);}},[request]);
 useEffect(()=>{alive.current=true;void refresh();return()=>{alive.current=false;clearTimeout(timer.current);};},[refresh]);
 async function apply(body:object){setBusy(true);setError("");try{await request(body);if(!alive.current)return false;setMessage("Applying OEM settings...");const start=Date.now();const poll=async()=>{try{const d=await request(undefined,true);if(!alive.current)return;setMessage(d.job?.message||"");if(["starting","applying"].includes(d.job?.phase)){if(Date.now()-start>180000)throw new Error("Still applying. Refresh before retrying.");timer.current=setTimeout(poll,1500);}else{if(d.job?.phase==="failed")setError(d.job.message);await refresh();setBusy(false);}}catch(e){if(alive.current){setError((e as Error).message);setBusy(false);}}};timer.current=setTimeout(poll,1200);return true;}catch(e){if(alive.current){setError((e as Error).message);setBusy(false);}return false;}}
 return {data,busy,error,message,refresh,apply};
}
export function Check({label,value,onChange,disabled=false}:{label:string;value:boolean;onChange:(v:boolean)=>void;disabled?:boolean}){return <label className="flex items-center gap-3 text-sm"><input type="checkbox" checked={!!value} disabled={disabled} onChange={e=>onChange(e.target.checked)}/>{label}</label>;}
export function Choice({label,value,options,onChange,disabled=false}:{label:string;value:string|number;options:(readonly [string|number,string])[];onChange:(v:string)=>void;disabled?:boolean}){return <label className="grid gap-2 text-sm">{label}<select aria-label={label} className="h-10 min-w-0 rounded-md border bg-background px-3" value={value} disabled={disabled} onChange={e=>onChange(e.target.value)}>{options.map(([v,t])=><option key={v} value={v}>{t}</option>)}</select></label>;}
