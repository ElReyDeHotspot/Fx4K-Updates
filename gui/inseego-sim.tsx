"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { toast } from "sonner";
import { authFetch } from "@/lib/auth-fetch";
import { CellularPageHeader } from "@/components/cellular/page-header";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { CardFoot } from "@/components/ui/card-foot";
import { SaveButton } from "@/components/ui/save-button";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { Checkbox } from "@/components/ui/checkbox";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import InseegoEsim from "@/components/inseego-esim";
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { MaterialSymbol } from "@/components/ui/material-symbol";

const API = "/cgi-bin/quecmanager/cellular/inseego_sim.sh";
type Mode = "manual" | "auto_select" | "auto_switch";
type Slot = { slot: number; present: boolean; selectable?: boolean; ready: boolean; active: boolean; preferred: boolean; carrier: string; connected: boolean; iccid_suffix: string | null };
type BootConfig = { selectionCriteria: string; dlMinSpeed: number; ulMinSpeed: number; moveToSecondSim: number; onlyThresholdMeets: number; deactivateUnselectedSim: number; sim1Enabled: number; sim2Enabled: number };
type SimStatus = { active_slot: number | null; auto_switch: boolean; boot_auto_select: boolean | null; boot_next_start: boolean; selection_mode: Mode; switch_status: number; switching: boolean; slots: Slot[]; boot_config: BootConfig | null };
type Policy = { slot: number; [key: string]: number };
async function request(body?: object, view = "status") {
  const response = await authFetch(`${API}?view=${view}`, body ? { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) } : { cache: "no-store" });
  const value = await response.json();
  if (!response.ok || !value.success) throw new Error(value.detail || "Could not contact the SIM manager.");
  return value;
}

function BootCriteria({ config, blocked, onSave }: { config: BootConfig; blocked: boolean; onSave: (value: BootConfig) => Promise<void> }) {
  const [draft, setDraft] = useState(config);
  const [source, setSource] = useState(JSON.stringify(config));
  const [saving, setSaving] = useState(false);
  const key = JSON.stringify(config);
  if (source !== key) { setSource(key); setDraft(config); }
  const changed = JSON.stringify(draft) !== key;
  const valid = [draft.dlMinSpeed, draft.ulMinSpeed].every(value => Number.isFinite(value) && value >= 1 && value <= 2500) && draft.sim1Enabled + draft.sim2Enabled > 0;
  async function save() { setSaving(true); try { await onSave(draft); } finally { setSaving(false); } }
  return <Card className="border-primary/15"><CardHeader><CardTitle>Auto-Select criteria</CardTitle><CardDescription>Choose how startup speed tests compare your SIMs.</CardDescription></CardHeader><CardContent className="space-y-5">
    <div className="grid gap-4 @3xl/main:grid-cols-3">
      <label className="space-y-2 text-sm font-medium"><span>Choose the best SIM by</span><Select value={draft.selectionCriteria} onValueChange={value => setDraft({ ...draft, selectionCriteria: value })} disabled={blocked || saving}><SelectTrigger className="w-full" aria-label="Auto-Select criterion"><SelectValue/></SelectTrigger><SelectContent><SelectItem value="DL">Download speed</SelectItem><SelectItem value="UL">Upload speed</SelectItem><SelectItem value="DLUL">Download and upload</SelectItem></SelectContent></Select></label>
      {([['dlMinSpeed', 'Minimum download'], ['ulMinSpeed', 'Minimum upload']] as const).map(([field, label]) => <label key={field} className="space-y-2 text-sm font-medium"><span>{label} (Mbps)</span><Input aria-label={`${label} in Mbps`} type="number" min={1} max={2500} step="any" value={Number.isFinite(draft[field]) ? draft[field] : ""} onChange={event => setDraft({ ...draft, [field]: event.target.value === "" ? NaN : Number(event.target.value) })} disabled={blocked || saving}/></label>)}
    </div>
    <div className="grid gap-4 @3xl/main:grid-cols-2">{([
      ['sim1Enabled','Include SIM 1 in startup tests'], ['sim2Enabled','Include SIM 2 in startup tests'],
      ['moveToSecondSim','Test both SIMs even if the first meets minimum speeds'], ['onlyThresholdMeets','Only select a SIM that meets minimum speeds'],
      ['deactivateUnselectedSim','Deactivate the unselected SIM after testing'],
    ] as const).map(([field, label]) => <label key={field} className="flex items-start gap-3 text-sm"><Checkbox className="mt-0.5" checked={draft[field] === 1} disabled={blocked || saving} onCheckedChange={value => setDraft({ ...draft, [field]: value === true ? 1 : 0 })}/><span>{label}</span></label>)}</div>
    <CardFoot status={<span className="text-xs text-muted-foreground">{!valid ? "Use speeds from 1 to 2500 Mbps and include at least one SIM." : "Startup tests use mobile data and temporarily switch SIMs."}</span>} actions={<><Button variant="ghost" disabled={!changed || saving} onClick={() => setDraft(config)}>Discard</Button><SaveButton label="Save criteria" isSaving={saving} saved={false} disabled={blocked || !changed || !valid} onClick={() => void save()}/></>}/>
  </CardContent></Card>;
}

export function InseegoSim() {
  const [data, setData] = useState<SimStatus>();
  const [policies, setPolicies] = useState<Policy[]>();
  const [error, setError] = useState("");
  const [policyError, setPolicyError] = useState("");
  const [busy, setBusy] = useState(false);
  const [showEsim, setShowEsim] = useState(false);
  const [confirmPowerOff, setConfirmPowerOff] = useState(false);
  const [powerJob, setPowerJob] = useState<{phase:string;message:string} | null>(null);
  const [target, setTarget] = useState<number | null>(null);
  const pending = useRef<{ slot: number; started: number } | null>(null);
  const reading = useRef(false);
  const transitionStarted = useRef<number | null>(null);
  const [transitionSlow,setTransitionSlow] = useState(false);
  const refresh = useCallback(async () => {
    if (reading.current) return;
    reading.current = true;
    try {
      const value: SimStatus = await request(); setData(value); setError("");
      if(value.switching){if(transitionStarted.current==null)transitionStarted.current=performance.now();setTransitionSlow(performance.now()-transitionStarted.current>45000);}
      else {transitionStarted.current=null;setTransitionSlow(false);}
      const job = pending.current;
      if (job && value.active_slot === job.slot && value.switch_status === 3 && value.slots.some(slot => slot.slot === job.slot && slot.active)) {
        pending.current = null; setTarget(null); toast.success(`SIM ${job.slot} is active.`);
      } else if (job && (value.switch_status === 2 || performance.now() - job.started > 150000)) {
        pending.current = null; setTarget(null); const message = "The SIM switch was not confirmed. Check the current active SIM before retrying."; setError(message); toast.error(message);
      }
    } catch (cause) { setError((cause as Error).message); }
    finally { reading.current = false; }
  }, []);
  const readPolicy = useCallback(async () => {
    try { const value = await request(undefined, "policy"); setPolicies(value.slots); setPolicyError(""); }
    catch (cause) { setPolicyError((cause as Error).message); }
  }, []);
  useEffect(() => { const timer = setTimeout(() => { void refresh(); void readPolicy(); }, 0); return () => clearTimeout(timer); }, [refresh, readPolicy]);
  useEffect(() => { const timer = setInterval(() => void refresh(), target || data?.switching ? 2000 : 10000); return () => clearInterval(timer); }, [refresh, target, data?.switching]);
  async function handleSelectSim(slot: number) {
    setBusy(true); setError("");
    try {
      if (data?.selection_mode !== "manual") {
        const manualState: SimStatus = await request({ action: "mode", mode: "manual" });
        if (manualState.selection_mode !== "manual") throw new Error("Manual SIM selection could not be confirmed.");
        setData(manualState);
      }
      const value = await request({ action: "select", slot });
      if (value.already_active) toast.success(`SIM ${slot} is already active.`);
      else { pending.current = { slot, started: performance.now() }; setTarget(slot); }
      await refresh();
    } catch (cause) { const message = (cause as Error).message; setError(message); toast.error(message); await refresh(); }
    finally { setBusy(false); }
  }
  async function mode(value: Mode) {
    setBusy(true);
    try { setData(await request({ action: "mode", mode: value })); setError(""); toast.success(value === "manual" ? "Manual SIM selection enabled." : value === "auto_select" ? "Auto-Select enabled for startup." : "Automatic SIM switching enabled."); }
    catch (cause) { const message = (cause as Error).message; setError(message); toast.error(message); await refresh(); }
    finally { setBusy(false); }
  }
  async function saveConfig(config: BootConfig) {
    setBusy(true);
    try { setData(await request({ action: "boot_config", config })); setError(""); toast.success("Auto-Select criteria saved."); }
    catch (cause) { const message = (cause as Error).message; setError(message); toast.error(message); }
    finally { setBusy(false); }
  }
  async function returnToPhysical(slot: number) {
    setConfirmPowerOff(false);
    setPowerJob({phase:"running",message:"Returning to physical SIM…"});
    try {
      if (data && data.selection_mode!=="manual") {
        const manualState:SimStatus=await request({action:"mode",mode:"manual"});
        if(manualState.selection_mode!=="manual")throw new Error("Manual SIM selection could not be confirmed.");
        setData(manualState);
      }
      const response = await authFetch("/cgi-bin/quecmanager/cellular/inseego_esim.sh", {
        method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({action:"return_physical",slot,confirmed:true}),
      });
      const value = await response.json();
      if (!response.ok || !value.success) throw new Error(value.detail || "Could not return to the physical SIM.");
      setPowerJob(value.job);
    } catch (cause) { setPowerJob({phase:"failed",message:(cause as Error).message}); }
  }
  useEffect(() => {
    if (powerJob?.phase !== "running") return;
    let live = true;
    const timer = setInterval(async () => {
      try {
        const response = await authFetch("/cgi-bin/quecmanager/cellular/inseego_esim.sh",{cache:"no-store"});
        const value = await response.json();
        if (!response.ok || !value.success) throw new Error(value.detail || "Could not read physical SIM recovery status. Refresh before retrying.");
        if (live) { setPowerJob(value.job); if(value.job.phase !== "running") void refresh(); }
      } catch (cause) { if (live) setPowerJob({phase:"failed",message:(cause as Error).message}); }
    },1500);
    return () => { live=false;clearInterval(timer); };
  },[powerJob?.phase,refresh]);
  useEffect(() => { if (window.location.hash === "#esim") setShowEsim(true); }, []);
  useEffect(() => { if (showEsim) document.getElementById("esim-setup")?.scrollIntoView({behavior:"smooth",block:"start"}); }, [showEsim]);
  const blocked = !data || !!error || busy || target != null || data.switching || powerJob?.phase === "running";
  return <div className="@container/main flex flex-col gap-5 p-2">
    <CellularPageHeader title="SIM Selection" description="Select a SIM slot or set up an eSIM." actions={<Button variant="tonal-neutral" onClick={() => { void refresh(); void readPolicy(); }}><MaterialSymbol name="refresh" size={18}/>Refresh</Button>}/>
    {error && <p role="alert" className="rounded-xl bg-destructive/10 p-4 text-sm text-destructive">{error}{data ? " Last available status is shown." : ""}</p>}
    {(target != null || data?.switching) && <p role="status" className="flex items-center gap-3 rounded-xl bg-primary/10 p-4 text-sm"><MaterialSymbol name="refresh" size={18} className="animate-spin"/>{transitionSlow ? "SIM status has not settled. Use Return to Physical to recover a physical slot, or refresh to recheck." : target ? `Switching to SIM ${target}…` : "The modem is changing SIM routing. Waiting for a confirmed slot."}</p>}
    {!data && !error && <div role="status" className="grid gap-5 @3xl/main:grid-cols-2">{[1,2].map(slot => <div key={slot} className="h-64 animate-pulse rounded-2xl bg-muted"/>)}<span className="sr-only">Reading SIM settings…</span></div>}
    <Card className="border-primary/15">
      <CardHeader><div className="flex flex-wrap items-center justify-between gap-3">
        <CardTitle>Choose your SIM</CardTitle>
        <Badge variant={data?.slots.some(slot => slot.active && slot.connected) ? "success" : "muted"}>
          {data?.active_slot ? `Slot${data.active_slot} active` : "No active slot"}
        </Badge>
      </div></CardHeader>
      <CardContent className="space-y-4">
        <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
          {[1,2].map(number => {
            const slot = data?.slots.find(item => item.slot === number);
            const status = !data ? "Reading SIM…" : slot?.active
              ? slot.connected ? "Active · connected" : slot.ready ? "Active · reconnecting" : "Active · initializing"
              : !slot?.present ? "No SIM detected" : slot.ready ? "Ready" : "Select to initialize";
            return <div key={number} className="space-y-3 rounded-xl border p-4">
              <Button className="h-12 w-full" variant={slot?.active ? "tonal-neutral" : "default"}
                disabled={blocked || !!slot?.active} aria-describedby={`slot-${number}-status`}
                onClick={() => void handleSelectSim(number)}>
                <MaterialSymbol name={slot?.active ? "check" : "swap_horiz"} size={18}/>
                Select Slot{number}
              </Button>
              <div id={`slot-${number}-status`} className="space-y-1 text-sm">
                <p className="font-medium">Physical SIM {number}</p>
                {number === 2 && <p className="text-xs text-muted-foreground">Shared with eSIM when eSIM is powered on.</p>}
                <p className="text-muted-foreground">{status}</p>
                {slot?.carrier && <p className="truncate text-muted-foreground">{slot.carrier}</p>}
                {slot?.iccid_suffix && <p className="text-xs text-muted-foreground">ICCID ending {slot.iccid_suffix}</p>}
              </div>
            </div>;
          })}
          <div className="space-y-3 rounded-xl border p-4">
            <Button className="h-12 w-full" variant="tonal-neutral" disabled={blocked}
              aria-expanded={showEsim} aria-controls="esim-setup" onClick={() => setShowEsim(true)}>
              <MaterialSymbol name="settings" size={18}/>Setup eSIM
            </Button>
            <p className="text-sm text-muted-foreground">Download and manage profiles, APN and roaming.</p>
          </div>
          <div className="space-y-3 rounded-xl border p-4">
            <Button className="h-12 w-full" variant="tonal-neutral" disabled={busy || target!=null || powerJob?.phase==="running"} onClick={() => setConfirmPowerOff(true)}>
              Return to Physical
            </Button>
            <p className="text-sm text-muted-foreground">Choose physical Slot 1 or Slot 2 and verify SIM readiness. Neither slot is locked.</p>
          </div>
        </div>
        <p className="text-xs text-muted-foreground">Selecting a slot uses manual SIM selection and briefly interrupts cellular data. Opening Setup eSIM does not switch slots.</p>
        {powerJob && <p role={powerJob.phase === "failed" ? "alert" : "status"} className={powerJob.phase === "failed" ? "text-sm text-destructive" : "text-sm text-muted-foreground"}>{powerJob.message}</p>}
      </CardContent>
    </Card>
    <AlertDialog open={confirmPowerOff} onOpenChange={setConfirmPowerOff}>
      <AlertDialogContent><AlertDialogHeader><AlertDialogTitle>Return to Physical</AlertDialogTitle>
        <AlertDialogDescription>Choose the physical SIM to use. The router will reinitialize SIM routing and verify that card. Cellular data may disconnect. Neither slot is locked and installed eSIM profiles are retained.</AlertDialogDescription>
      </AlertDialogHeader><AlertDialogFooter><AlertDialogCancel>Cancel</AlertDialogCancel><AlertDialogAction onClick={() => void returnToPhysical(1)}>Slot 1</AlertDialogAction><AlertDialogAction onClick={() => void returnToPhysical(2)}>Slot 2</AlertDialogAction></AlertDialogFooter></AlertDialogContent>
    </AlertDialog>
    {showEsim && <section id="esim-setup" className="space-y-3 scroll-mt-5" aria-label="eSIM setup">
      <div className="flex items-center justify-between gap-3"><h2 className="text-lg font-semibold">Setup eSIM</h2><Button variant="ghost" onClick={() => setShowEsim(false)}>Close setup</Button></div>
      <InseegoEsim activeSlot={data?.active_slot} onOperationComplete={refresh}/>
    </section>}
    <details className="rounded-xl border p-4">
      <summary className="cursor-pointer text-sm font-medium">Advanced SIM settings</summary>
      <div className="mt-5 space-y-5">
    <div className="grid items-stretch gap-5 @3xl/main:grid-cols-2">{([
      { key: "auto_select", title: "Auto-Select SIM", description: "Use speed tests at startup to choose the best SIM.", detail: "Compares download, upload, or both using the criteria below." },
      { key: "auto_switch", title: "Auto-Switch SIM", description: "Switch SIMs automatically while the router is running.", detail: "Uses Inseego’s connection monitoring, signal thresholds and failback policy." },
    ] as const).map(item => { const enabled = data?.selection_mode === item.key; return <Card key={item.key} className="border-primary/15"><CardHeader><div className="flex flex-wrap items-start justify-between gap-3"><CardTitle>{item.title}</CardTitle><Badge variant={enabled ? "success" : "muted"}><MaterialSymbol name={enabled ? "check" : "info"} size={12}/>{enabled ? "Enabled" : "Off"}</Badge></div><CardDescription>{item.description}</CardDescription></CardHeader><CardContent className="flex flex-1 flex-col gap-4"><p className="text-sm text-muted-foreground">{item.detail}</p><p className="text-xs text-muted-foreground">Enabling this turns off {item.key === "auto_select" ? "Auto-Switch" : "Auto-Select"}. {item.key === "auto_select" && "It runs at the next startup; this button does not restart the router."}</p><Button className="mt-auto" variant={enabled ? "tonal-neutral" : "default"} disabled={blocked || data?.boot_auto_select == null} onClick={() => void mode(enabled ? "manual" : item.key)}>{enabled ? `Disable ${item.title}` : `Enable ${item.title}`}</Button></CardContent></Card>; })}</div>
    {data?.boot_config && <BootCriteria config={data.boot_config} blocked={blocked} onSave={saveConfig}/>}
    <Card className="border-primary/15"><CardHeader><CardTitle>Auto-Switch policy</CardTitle><CardDescription>Current per-SIM signal and failback settings from the stock firmware.</CardDescription></CardHeader><CardContent className="space-y-4">
      {policyError && <p role="alert" className="text-sm text-destructive">{policyError}</p>}
      {!policies && !policyError && <p className="text-sm text-muted-foreground">Reading automatic-switch policy…</p>}
      {policies?.length === 0 && <p className="text-sm text-muted-foreground">No per-SIM policy is available.</p>}
      <div className="grid gap-4 @3xl/main:grid-cols-2">{policies?.map(policy => <dl key={policy.slot} className="space-y-3 rounded-xl bg-muted/40 p-4 text-sm"><div className="font-semibold">SIM {policy.slot}</div>{[
        ['Signal threshold', policy.signal_quality === 1 && policy.rsrp != null ? `${policy.rsrp} dBm for ${policy['time duration'] ?? '—'} seconds` : 'Off / unavailable'],
        ['Signal switch limit', policy['max signal strength switches'] != null ? String(policy['max signal strength switches']) : 'Not reported'],
        ['Signal backoff', policy['signal strength backoff time period'] != null ? `${policy['signal strength backoff time period']} minutes` : 'Not reported'],
        ['Failback', policy.failback_switch === 1 ? 'Enabled' : 'Off / unavailable'],
      ].map(([label,value]) => <div key={label} className="flex justify-between gap-3"><dt className="text-muted-foreground">{label}</dt><dd className="text-right font-medium tabular-nums">{value}</dd></div>)}</dl>)}</div>
    </CardContent></Card>
      </div>
    </details>
  </div>;
}
