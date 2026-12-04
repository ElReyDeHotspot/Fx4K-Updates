"use client";
import {useEffect,useState} from "react";
import {Battery} from "lucide-react";
import {authFetch} from "@/lib/auth-fetch";
import {Card,CardHeader,CardTitle,CardContent} from "@/components/ui/card";
type Reading={success:boolean;stale:boolean;installed:boolean|null;percentage:number|null;sampled_at?:number};
export function InseegoBattery(){
 const [reading,setReading]=useState<Reading>();
 useEffect(()=>{let alive=true;async function read(){try{const r=await authFetch("/cgi-bin/quecmanager/system/battery.sh",{cache:"no-store"});const v:Reading=await r.json();if(!r.ok||!v.success)throw Error();if(alive)setReading(v);}catch{if(alive)setReading({success:false,stale:true,installed:null,percentage:null});}}void read();const timer=setInterval(()=>void read(),15000);return()=>{alive=false;clearInterval(timer);};},[]);
 const known=reading&&!reading.stale,installed=known?reading.installed:null;
 const percent=installed===true&&typeof reading?.percentage==="number"&&Number.isInteger(reading.percentage)&&reading.percentage>=0&&reading.percentage<=100?reading.percentage:null;
 return <Card><CardHeader><CardTitle className="flex items-center gap-2"><Battery className="size-5" aria-hidden="true"/>Internal battery</CardTitle></CardHeader><CardContent className="space-y-3 text-sm"><dl className="grid grid-cols-2 gap-4"><div><dt className="text-muted-foreground">Installed</dt><dd className="mt-1 text-xl font-semibold">{installed===true?"Yes":installed===false?"No":reading?"Unavailable":"Reading…"}</dd></div><div><dt className="text-muted-foreground">Charge</dt><dd className="mt-1 text-xl font-semibold">{percent!==null?`${percent}%`:"Not available"}</dd></div></dl>{percent!==null&&<div role="progressbar" aria-label="Battery charge" aria-valuemin={0} aria-valuemax={100} aria-valuenow={percent} className="h-2 overflow-hidden rounded-full bg-muted"><div className="h-full bg-primary" style={{width:`${percent}%`}}/></div>}<p className="text-xs text-muted-foreground">{installed===false?"No internal battery detected. External power is supplying the router.":installed===true?"Battery detected by the router. Readings refresh about every 15 seconds.":"Waiting for a fresh battery reading from the router."}</p></CardContent></Card>;
}
