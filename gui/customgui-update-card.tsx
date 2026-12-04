"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Switch } from "@/components/ui/switch";
import { AlertDialog, AlertDialogContent, AlertDialogHeader, AlertDialogTitle, AlertDialogDescription, AlertDialogFooter, AlertDialogCancel, AlertDialogAction } from "@/components/ui/alert-dialog";
import { authFetch } from "@/lib/auth-fetch";

type UpdateState = {
  success: boolean; enrolled: boolean; current_version: string;
  published_version: string; update_available: boolean; phase: string;
  message: string; detail?: string; auto_update?: {enabled:boolean;interval_hours:number;last_attempt:number|null;next_attempt:number|null;last_result:string|null};
};
const endpoint = "/cgi-bin/quecmanager/system/fx4k_update.sh";

export default function CustomGuiUpdateCard() {
  const [state, setState] = useState<UpdateState | null>(null);
  const [error, setError] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [confirmAuto, setConfirmAuto] = useState(false);
  const alive = useRef(true);
  const busy = submitting || state?.phase === "checking" || state?.phase === "installing";
  const refresh = useCallback(async () => {
    const response = await authFetch(endpoint, { cache: "no-store" });
    if (!response.ok) throw new Error("Could not read update status.");
    const next: UpdateState = await response.json();
    if (!next.success) throw new Error(next.detail || "Could not read update status.");
    if (alive.current) { setState(next); setError(""); }
  }, []);
  useEffect(() => {
    alive.current = true;
    void refresh().catch((e: Error) => { if (alive.current) setError(e.message); });
    // Keep polling across the brief web-service restart during installation.
    const timer = setInterval(() => { void refresh().catch(() => {}); }, 2500);
  return () => { alive.current = false; clearInterval(timer); };
  }, [refresh]);
  const act = async (action: "check" | "install") => {
    setSubmitting(true); setError("");
    try {
      const response = await authFetch(endpoint, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ action }) });
      const next: UpdateState = await response.json();
      if (!response.ok || !next.success) throw new Error(next.detail || "Could not start the update.");
      if (alive.current) setState(next);
    } catch (e) { if (alive.current) setError(e instanceof Error ? e.message : "Could not start the update."); }
    finally { if (alive.current) setSubmitting(false); }
  };
  const saveAuto = async (enabled: boolean, interval_hours: number) => {
    setConfirmAuto(false);setSubmitting(true);setError("");
    try {
      const response=await authFetch(endpoint,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({action:"auto",enabled,interval_hours,confirmed:true})});
      const next:UpdateState=await response.json();if(!response.ok||!next.success)throw Error(next.detail||"Could not save automatic QManager updates.");if(alive.current)setState(next);
    }catch(e){if(alive.current)setError(e instanceof Error?e.message:"Could not save automatic QManager updates.");}finally{if(alive.current)setSubmitting(false);}
  };
  const auto=state?.auto_update;const hours=auto?.interval_hours||24;
  return (
    <><Card className="rounded-hero border-0 bg-surface shadow-[var(--shadow-whisper)]">
      <CardHeader className="p-7">
        <CardTitle>QManager Software Updates</CardTitle>
        <CardDescription>Updates the QManager dashboard and tools only. This does not install Inseego router firmware.</CardDescription>
      </CardHeader>
      <CardContent className="flex flex-col gap-5 p-7 pt-0">
        <dl className="grid grid-cols-[auto_1fr] gap-x-6 gap-y-2 text-sm">
          <dt>Installed</dt><dd className="font-mono">{state?.current_version || "Reading…"}</dd>
          <dt>Published</dt><dd className="font-mono">{state?.published_version || "Check for updates"}</dd>
        </dl>
        <div role="status" aria-live="polite" className="text-sm text-on-surface-variant">
          {state?.phase === "checking" ? "Checking the signed update feed…" : state?.phase === "installing" ? "Installing QManager… This page will reconnect automatically." : state?.phase === "complete" ? state.message : state?.phase === "failed" ? state.message : state?.published_version ? state.update_available ? "An update is ready to install." : "QManager is up to date." : "Check to see whether a newer version is available."}
        </div>
        {state && !state.enrolled && <p className="text-sm">Enroll this box using the setup guide before installing updates.</p>}
        {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
        <div className="flex flex-wrap gap-3">
          <Button variant="tonal-neutral" disabled={busy || !state?.enrolled} onClick={() => void act("check")}>Check for updates</Button>
          <Button disabled={busy || !state?.enrolled || !state.update_available} onClick={() => void act("install")}>Update QManager</Button>
          {state?.phase === "complete" && <Button variant="tonal-neutral" onClick={() => window.location.reload()}>Reload QManager</Button>}
        </div>
        <a className="text-sm text-primary underline" href="https://github.com/ElReyDeHotspot/Fx4K-Updates/blob/main/docs/UPDATING.md" target="_blank" rel="noreferrer">Setup and recovery guide</a>
      </CardContent>
    </Card>
    <Card><CardHeader><CardTitle>Automatic QManager updates</CardTitle><CardDescription>Optional automatic installation of newer, verified signed QManager releases. Off by default. Inseego firmware OTA is controlled separately below.</CardDescription></CardHeader>
      <CardContent className="space-y-5">
        <div className="flex items-center justify-between gap-4"><label htmlFor="qmanager-auto-update" className="font-medium">Automatic QManager updates</label><Switch id="qmanager-auto-update" checked={auto?.enabled===true} disabled={submitting||!state?.enrolled} onCheckedChange={enabled=>enabled?setConfirmAuto(true):void saveAuto(false,hours)}/></div>
        <label className="grid gap-2 text-sm">Check frequency<select aria-label="QManager update frequency" className="h-10 w-full rounded-md border bg-background px-3" value={hours} disabled={submitting||!state?.enrolled||!auto?.enabled} onChange={e=>void saveAuto(true,Number(e.target.value))}><option value={24}>Every 24 hours</option><option value={72}>Every 3 days</option><option value={168}>Every week</option></select></label>
        <div role="status" className="rounded-lg border p-3 text-sm">{!auto?.enabled?"Automatic QManager updates are OFF. Manual updates remain available.":auto.next_attempt?`Next scheduled check: ${new Date(auto.next_attempt*1000).toLocaleString()}`:"First check runs after the five-minute startup and enabling delay."}</div>
        <p className="text-sm text-muted-foreground">Downloads use the current Internet connection, including cellular data. QManager may briefly disconnect during installation; the router is not rebooted. Turning this OFF prevents future automatic installations and lets an installation already started finish.</p>
        <p className="text-sm font-medium">This option does not enable or change Inseego firmware OTA.</p>
      </CardContent>
    </Card>
    <AlertDialog open={confirmAuto} onOpenChange={setConfirmAuto}><AlertDialogContent><AlertDialogHeader><AlertDialogTitle>Enable automatic QManager updates?</AlertDialogTitle><AlertDialogDescription>Check the signed QManager feed on the selected schedule and install newer releases automatically. Downloads may use cellular data and briefly restart the QManager interface. Inseego router firmware OTA remains a separate setting.</AlertDialogDescription></AlertDialogHeader><AlertDialogFooter><AlertDialogCancel>Cancel</AlertDialogCancel><AlertDialogAction onClick={()=>void saveAuto(true,hours)}>Enable QManager auto updates</AlertDialogAction></AlertDialogFooter></AlertDialogContent></AlertDialog>
    </>

  );
}
