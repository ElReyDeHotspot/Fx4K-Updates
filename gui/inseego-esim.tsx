"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { normalizeActivationCode } from "@/lib/esim-activation-code";
import { authFetch } from "@/lib/auth-fetch";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

type Action = "info" | "status" | "power" | "unlock" | "download" | "enable" | "use" | "apn" | "proxy_check" | "guide_start" | "guide_reboot" | "guide_use_existing" | "guide_finish" | "guide_cancel";
import { euiccSummary, modemSummary, profilesIn, profileState, type InfoRow } from "@/lib/inseego-esim-info";
type Reply = { success: boolean; detail?: string; agent_available: boolean; wifi_wan_ready?:boolean; info: unknown; guide?: { step: string }; apn?: unknown; modem?: unknown; service?: {profile_id:number;checked_at:number;ipv4:string;ipv6:string;internet_verified:boolean}; job: { phase?: string; action?: string; message?: string; updated_at?:number } };
const endpoint = "/cgi-bin/quecmanager/cellular/inseego_esim.sh";

function InfoGrid({ rows }: { rows: InfoRow[] }) {
  return <dl className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">{rows.map(row=><div key={row.label} className="min-w-0 space-y-1 rounded-lg bg-muted/40 px-4 py-3">
    <dt className="text-xs font-medium text-muted-foreground">{row.label}</dt><dd className="break-words font-mono text-sm tabular-nums [overflow-wrap:anywhere]">{row.value}</dd>
  </div>)}</dl>;
}

export default function InseegoEsim({ activeSlot, onOperationComplete }: {activeSlot?:number|null;onOperationComplete?:()=>void} = {}) {
  const [data, setData] = useState<Reply>();
  const [error, setError] = useState("");
  const [lpa, setLpa] = useState("");
  const normalizedLpa = normalizeActivationCode(lpa);
  const [useAfterDownload, setUseAfterDownload] = useState(true);
  const [route, setRoute] = useState("direct");
  const routeChosen = useRef(false);
  const [apnMode, setApnMode] = useState("auto");
  const [apn, setApn] = useState("");
  const [roaming, setRoaming] = useState(false);
  const [mobileData, setMobileData] = useState(true);
  const [pending, setPending] = useState<{ action: Action; profile?: number; guided?: boolean } | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const inFlight = useRef(false);
  const reportedCompletion = useRef("");
  const alive = useRef(true);
  const busy = submitting || data?.job.phase === "running";
  const blocked = busy || !data?.agent_available;
  const profiles = profilesIn(data?.info);
  const euicc = euiccSummary(data?.info);
  const modem = modemSummary(data?.modem);
  const snapshot = data?.modem as {read_at?:number} | undefined;
  const infoSnapshot = data?.info as {read_at?:number} | undefined;
  const apnSnapshot = data?.apn as {mode?:string;apn?:string;roaming_requested?:boolean;mobile_data_requested?:boolean;apn_readback_verified?:boolean} | undefined;
  const actionLabels:Record<string,string>={info:"Reading eUICC information",status:"Reading modem status",power:"Powering on the eUICC",unlock:"Verifying eSIM access",download:"Downloading eSIM profile",enable:"Enabling eSIM profile",use:"Connecting eSIM",apn:"Applying APN and roaming",proxy_check:"Checking workstation proxy"};
  const guideStep = data?.guide?.step || "idle";
  const guideActive = guideStep !== "idle" && guideStep !== "complete";
  const formBlocked = blocked || pending !== null;
  const guideInstructions: Record<string, string> = {
    unlock: "Step 1: Verify / unlock eSIM access. Read-back will determine whether one reboot is required.",
    reboot: "Step 2: Reboot once to apply the unlock. Progress is saved on the router. After reconnecting, return here to continue.",
    power: "Step 3: Prepare eSIM. QManager checks power and selects Slot2.",
    download: "Step 4: Choose the download route and enter an activation code below, or use an already installed profile.",
    enable: "Step 5: Choose Use eSIM beside your profile to connect and verify Internet access.",
    apn: "Step 6: Choose the carrier APN, roaming and mobile-data settings below, then apply them.",
    finish: "Step 7: Finish setup after reviewing the connection result. Use Check connection beside your profile to test again.",
    complete: "Setup complete. Refresh modem status to review cellular attachment, signal and addresses.",
  };
  useEffect(()=>{if(data?.wifi_wan_ready && !routeChosen.current)setRoute("wifi");},[data?.wifi_wan_ready]);
  const refresh = useCallback(async () => {
    const response = await authFetch(endpoint, { cache: "no-store" });
    const next: Reply = await response.json();
    if (!response.ok || !next.success) throw new Error(next.detail || "Could not read eSIM status.");
    if (alive.current && !inFlight.current) { setData(next); setError(""); }
  }, []);
  useEffect(() => {
    alive.current = true;
    void refresh().catch((e: Error) => { if (alive.current) setError(e.message); });
    const timer = setInterval(() => { void refresh().catch(() => { if(alive.current)setError("Status refresh failed. The last available information is shown; the operation state is not confirmed."); }); }, 2500);
    return () => { alive.current = false; clearInterval(timer); };
  }, [refresh]);
  useEffect(() => {
    if (data?.job.phase !== "complete" && data?.job.phase !== "failed") return;
    const key = `${data.job.action}:${data.job.updated_at}:${data.job.phase}`;
    if (reportedCompletion.current !== key) { reportedCompletion.current = key; onOperationComplete?.(); }
  }, [data?.job.phase, data?.job.action, data?.job.updated_at, onOperationComplete]);
  async function act(action: Action, profile?: number, guided = false) {
    if (inFlight.current || busy) return;
    inFlight.current = true; setSubmitting(true); setError(""); setPending(null);
    try {
      const response = await authFetch(endpoint, {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ action, confirmed: true, guided, ...(action === "download" ? { lpa: normalizedLpa, download_route: route, use_after_download: useAfterDownload } : {}), ...((action === "enable" || action === "use") ? { profile_id: profile } : {}), ...(action === "apn" ? { apn_mode: apnMode, apn, roaming, mobile_data: mobileData } : {}) }),
      });
      const next: Reply = await response.json();
      if (!response.ok || !next.success) throw new Error(next.detail || "Could not start the eSIM operation.");
      if (alive.current) { setData(next); if (action === "download") setLpa(""); }
    } catch (e) { if (alive.current) setError(e instanceof Error ? e.message : "Could not start the eSIM operation."); }
    finally { inFlight.current = false; if (alive.current) setSubmitting(false); }
  }
  const description = pending?.action === "guide_reboot"
    ? "Reboot the router now? Cellular data and this page will disconnect. The guide will resume after you reconnect and sign in."
    : pending?.action === "apn"
    ? `Apply ${apnMode === "auto" ? "automatic APN" : `custom APN (${apn})`}, roaming ${roaming ? "on" : "off"}, and mobile data ${mobileData ? "on" : "off"}? This updates profile 1 for custom APNs and may interrupt data. RoamGuard settings are retained.`
    : pending?.action === "use"
    ? `Use eSIM profile ${pending.profile}? QManager will prepare the eUICC, select Slot2 in manual SIM mode, enable this profile if needed, and check cellular Internet. Cellular data may disconnect. Saved APN, roaming and mobile-data choices are retained.`
    : pending?.action === "unlock"
    ? "Verify NV 67312 and write 0x00 only if eSIM access needs unlocking? QManager reads the value back. A newly unlocked modem needs one reboot; this button does not reboot it."
    : pending?.action === "power"
    ? "Prepare the eUICC and select Slot2 in manual SIM mode? An already-ready card is retained. Cellular data may disconnect."
    : pending?.action === "download"
    ? `Download this profile through ${route === "workstation" ? "the workstation USB proxy" : route === "wifi" ? "Wi-Fi WAN" : "the router’s Internet connection"}? The activation code may be single use. ${useAfterDownload ? "QManager will prepare eSIM if needed, download the profile, select Slot2 in manual mode, enable it and check cellular Internet. Saved APN and roaming settings are retained. If switching removes your router Internet connection, use the workstation USB proxy." : "The profile will be downloaded without enabling it."}`
    : `Enable profile ${pending?.profile}? This replaces the currently enabled eSIM profile and may disconnect cellular data. To return to a factory profile, select it from the reported profile list.`;
  return <Card className="border-primary/15" id="esim">
    <CardHeader><CardTitle>eSIM management</CardTitle><CardDescription>Manage the slot 2 eUICC from QManager. Use a local connection while changing profiles.</CardDescription></CardHeader>
    <CardContent className="space-y-5">
      {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
      {data && !data.agent_available && <p role="alert">modem-agent is missing. Install the next signed CustomGUI update to add it.</p>}
      <div role={data?.job.phase === "failed" ? "alert" : "status"} aria-live="polite" className={`space-y-1 rounded-xl border p-4 ${data?.job.phase === "failed" ? "border-destructive/40 text-destructive" : "bg-muted/30"}`}>
        <p className="text-sm font-semibold">{submitting ? "Starting operation" : busy ? actionLabels[data?.job.action||""]||"Operation in progress" : data?.job.phase === "failed" ? "Operation failed" : data?.job.phase === "complete" ? "Operation complete" : "Ready to read eSIM information"}</p>
        <p className="text-sm">{submitting ? "Sending your request…" : data?.job.message || "Refresh eUICC information to read the EID and installed profiles."}</p>
        {data?.job.updated_at && <p className="text-xs text-muted-foreground">Last update: {new Date(data.job.updated_at*1000).toLocaleTimeString()}</p>}
      </div>
      <section aria-labelledby="esim-unlock-title" className="space-y-3 rounded-xl border p-4">
        <h3 id="esim-unlock-title" className="font-semibold">Enable eSIM — NV 67312</h3>
        <p className="text-sm text-muted-foreground">For first-time eSIM setup, verify NV 67312 and unlock access if needed. QManager reads the value back and tells you whether a reboot is required. This does not download a profile or switch SIM slots.</p>
        <Button variant="outline" disabled={blocked} onClick={() => setPending({ action: "unlock", guided: guideStep === "unlock" })}>Verify / enable eSIM (NV 67312)</Button>
      </section>
      <p className="text-sm">Choose <strong>Use eSIM</strong> beside your profile. QManager prepares the eUICC, selects Slot2, enables the profile if needed, and checks Internet access.</p>
      {data?.service && <section className="space-y-2 rounded-xl border p-4" aria-label="Last eSIM connection check"><h3 className="font-semibold">Last connection check · Profile {data.service.profile_id}</h3><p className="text-sm">IPv4: {data.service.ipv4 === "passed" ? "Working" : data.service.ipv4 === "unavailable" ? "Not available" : "Check failed"} · IPv6: {data.service.ipv6 === "passed" ? "Working" : data.service.ipv6 === "unavailable" ? "Not available" : "Check failed"}</p><p className="text-xs text-muted-foreground">{new Date(data.service.checked_at*1000).toLocaleString()}. This is the last test result; use Check connection for a new reading.</p></section>}
      <section aria-labelledby="euicc-information-title" className="space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3"><h3 id="euicc-information-title" className="font-semibold">eUICC information</h3><Button variant="outline" disabled={blocked} onClick={() => void act("info")}>Refresh eUICC information</Button></div>
        <div className="grid gap-3" aria-label="Installed eSIM profiles">{profiles.map(profile=><div key={profile.profile_id} className="flex min-w-0 flex-col gap-3 rounded-xl border p-4 sm:flex-row sm:items-center sm:justify-between">
          <div className="min-w-0 space-y-1"><p className="font-semibold">{profile.name||`Profile ${profile.profile_id}`}</p><p className="text-sm text-muted-foreground">ID {profile.profile_id} · {profile.provider||"Provider not reported"} · {profileState(profile.state)}</p><p className="break-all font-mono text-xs">ICCID: {profile.iccid|| (profile.iccid_suffix ? `Ending ${profile.iccid_suffix}` : "Not reported")}</p></div>
          <Button className="w-full shrink-0 sm:w-auto" aria-label={`Use eSIM profile ${profile.profile_id}`} disabled={blocked} onClick={() => setPending({action:"use",profile:profile.profile_id,guided:guideStep==="enable"})}>{profileState(profile.state)==="Enabled" && activeSlot===2 ? "Check connection" : "Use eSIM"}</Button>
        </div>)}{!profiles.length && <p className="rounded-xl border p-4 text-sm text-muted-foreground">{data?.info!=null?"No installed profiles were reported. Add an eSIM below.":"Prepare eSIM to read installed profiles."}</p>}</div>
        <InfoGrid rows={[{label:"EID",value:euicc.eid || "Not yet read"},{label:"eUICC readiness",value:euicc.readiness},{label:"Installed eSIM profiles",value:data?.info!=null?String(profiles.length):"Not yet read"}]}/>
        <p className="text-xs text-muted-foreground">The EID identifies the embedded eUICC. Each installed profile has its own ICCID. {infoSnapshot?.read_at ? `Last read: ${new Date(infoSnapshot.read_at*1000).toLocaleString()}.` : "Power on the eUICC, then refresh to read it."}</p>
      </section>
      <details className="rounded-xl border p-4" open={!profiles.length || guideStep==="download" || undefined}><summary className="cursor-pointer font-semibold">Add eSIM</summary><section aria-labelledby="esim-download-title" className="space-y-3 border-t pt-5">
        <h3 id="esim-download-title" className="font-semibold">Download route</h3>
        <Select value={route} onValueChange={value=>{routeChosen.current=true;setRoute(value);}} disabled={formBlocked}><SelectTrigger aria-label="eSIM download route" className="w-full"><SelectValue /></SelectTrigger><SelectContent><SelectItem value="direct">Router Internet</SelectItem><SelectItem value="wifi">Wi-Fi WAN</SelectItem><SelectItem value="workstation">Workstation USB proxy</SelectItem></SelectContent></Select>
        {route === "wifi" && <p className="text-sm">{data?.wifi_wan_ready ? "Wi-Fi WAN is ready. The download stays on Wi-Fi while cellular switches." : "Connect Wi-Fi WAN and test its Internet connection before downloading."} <a className="underline" href="/local-network/wifi-wan/">Manage Wi-Fi WAN</a></p>}
        {route === "workstation" && <div className="space-y-3 rounded-xl bg-muted/40 p-4 text-sm"><p>Connect the router over USB ADB to a computer with Internet. Download and extract the helper, then run <code>Start-eSIM-Proxy.cmd</code> on Windows. Keep it open through the download. The helper starts a loopback proxy and sets ADB reverse forwarding; this page cannot launch a Windows program.</p><div className="flex flex-wrap gap-3"><a className="underline" href="/tools/esim-workstation-proxy.zip" download>Download workstation proxy kit</a><Button variant="outline" disabled={blocked} onClick={() => void act("proxy_check")}>Check proxy</Button></div></div>}
        <label htmlFor="esim-lpa" className="text-sm font-medium">Activation code</label><Input id="esim-lpa" type="password" autoComplete="off" spellCheck={false} placeholder="SM-DP+ address or LPA:1$address$matching-ID" value={lpa} disabled={formBlocked} onChange={event => setLpa(event.target.value)} />
        <p className="text-sm text-muted-foreground">Enter the carrier SM-DP+ address or full LPA code. Address-only downloads use a blank matching ID and require a pending profile assigned to this eUICC EID. For T-Mobile, use cust-005-v4-prod-atl2.gdsb.net when that is the address provided by your carrier QR code.</p><p className="text-sm text-muted-foreground">Codes are cleared after the request is accepted and are not saved in guide progress or job history.</p><label className="flex items-center gap-3 text-sm"><input type="checkbox" checked={useAfterDownload} disabled={formBlocked} onChange={event=>setUseAfterDownload(event.target.checked)} />Use this eSIM after download</label><Button disabled={blocked || normalizedLpa === null || (route === "wifi" && !data?.wifi_wan_ready)} onClick={() => setPending({ action: "download", guided: guideStep === "download" })}>{useAfterDownload ? "Download and use eSIM" : "Download eSIM"}</Button>
      </section></details>
      <details className="rounded-xl border p-4"><summary className="cursor-pointer font-semibold">Connection details</summary>      <section aria-labelledby="active-sim-information-title" className="space-y-4 border-t pt-5">
        <div className="flex flex-wrap items-center justify-between gap-3"><h3 id="active-sim-information-title" className="font-semibold">Active SIM identity</h3><Button variant="outline" disabled={blocked} onClick={() => void act("status")}>Refresh modem status</Button></div>
        <p className="text-sm text-muted-foreground">{modem.slot===1?"This modem snapshot is for Slot1. These identifiers belong to SIM 1, not an installed eSIM profile.":modem.slot===2?"This modem snapshot is for Slot2, which is shared with eSIM when enabled.":"Refresh modem status to identify the active SIM."}</p>
        {activeSlot!=null && modem.slot!=null && activeSlot!==modem.slot && <p role="status" className="rounded-lg border p-3 text-sm">Slot{activeSlot} is currently selected. Refresh modem status to replace the previous Slot{modem.slot} snapshot.</p>}
        <InfoGrid rows={modem.identity}/>
        <h4 className="text-sm font-semibold">Network and signal</h4><InfoGrid rows={modem.network}/>
        <p className="text-xs text-muted-foreground">{snapshot?.read_at ? `Modem snapshot: ${new Date(snapshot.read_at*1000).toLocaleString()}.` : "Snapshot time is unavailable."} Refresh for a new reading.</p>
      </section>
      </details>
      <details className="rounded-xl border p-4" open={guideActive || undefined}><summary className="cursor-pointer font-semibold">Guided full setup</summary>      <section aria-labelledby="esim-guide-title" className="space-y-3 rounded-xl border border-primary/30 p-4">
        <h3 id="esim-guide-title" className="font-semibold">Guided full setup</h3>
        <p className="text-sm">Unlock, reboot if needed, power, download or choose a profile, enable it, configure APN/roaming, and verify SIM 2. Each modem change requires your confirmation. Progress survives a reboot; activation codes are never saved with it.</p>
        {guideInstructions[guideStep] && <p role="status" className="text-sm font-medium">{guideInstructions[guideStep]}</p>}
        <div className="flex flex-wrap gap-3">
          {!guideActive && <Button disabled={blocked} onClick={() => void act("guide_start")}>{guideStep === "complete" ? "Restart guided setup" : "Start guided setup"}</Button>}
          {guideStep === "unlock" && <Button disabled={blocked} onClick={() => setPending({ action: "unlock", guided: true })}>Verify / unlock and continue</Button>}
          {guideStep === "reboot" && <Button disabled={blocked} onClick={() => setPending({ action: "guide_reboot", guided: true })}>Reboot and resume setup</Button>}
          {guideStep === "power" && <Button disabled={blocked} onClick={() => setPending({ action: "power", guided: true })}>Prepare eSIM and continue</Button>}
          {guideStep === "download" && <Button variant="outline" disabled={blocked} onClick={() => void act("guide_use_existing", undefined, true)}>Use an installed profile</Button>}
          {guideStep === "finish" && <Button disabled={blocked} onClick={() => void act("guide_finish", undefined, true)}>Verify SIM 2 and finish</Button>}
          {guideActive && <Button variant="outline" disabled={blocked} onClick={() => void act("guide_cancel")}>Close guide</Button>}
        </div>
      </section>
      </details>
      <Button variant="outline" disabled={blocked} onClick={() => setPending({ action: "power", guided: guideStep === "power" })}>Prepare eSIM / refresh profiles</Button>
      <details className="rounded-xl border p-4"><summary className="cursor-pointer font-medium">Advanced setup</summary><p className="my-3 text-sm text-muted-foreground">Use Enable eSIM — NV 67312 above for first-time unlocking. Use Prepare eSIM to turn on the eUICC and select Slot2.</p><div className="flex flex-wrap gap-3">
        <Button variant="outline" disabled={blocked} onClick={() => setPending({ action: "power", guided: guideStep === "power" })}>Power on eUICC</Button>
      </div></details>
      <details className="rounded-xl border p-4" open={guideStep==="apn" || undefined}><summary className="cursor-pointer font-semibold">APN and roaming</summary>      <section aria-labelledby="esim-apn-title" id="esim-apn" className="space-y-4 border-t pt-5">
        <h3 id="esim-apn-title" className="font-semibold">APN and roaming</h3>
        <Select value={apnMode} onValueChange={setApnMode} disabled={formBlocked}><SelectTrigger aria-label="APN mode" className="w-full"><SelectValue /></SelectTrigger><SelectContent><SelectItem value="auto">Automatic APN</SelectItem><SelectItem value="custom">Custom APN</SelectItem></SelectContent></Select>
        {apnMode === "custom" && <div className="space-y-2"><label htmlFor="esim-apn-value" className="text-sm">Carrier APN</label><Input id="esim-apn-value" value={apn} maxLength={100} autoComplete="off" disabled={formBlocked} onChange={event => setApn(event.target.value)} /></div>}
        <label className="flex items-center gap-3 text-sm"><input type="checkbox" checked={roaming} disabled={formBlocked} onChange={event => { setRoaming(event.target.checked); }} />Enable data roaming</label>
        <label className="flex items-center gap-3 text-sm"><input type="checkbox" checked={mobileData} disabled={formBlocked} onChange={event => setMobileData(event.target.checked)} />Enable mobile data</label>
        <p className="text-sm text-muted-foreground">Custom APNs replace profile 1 with an IPv4/IPv6 profile and no APN username/password. Automatic APN retains the saved profile. Use the carrier’s requirements; roaming can incur charges. These are draft choices, not a live reading.</p>
        <Button disabled={blocked || (apnMode === "custom" && !/^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*$/.test(apn))} onClick={() => setPending({ action: "apn", guided: guideStep === "apn" })}>Apply APN and roaming</Button>
        {apnSnapshot && <div className="space-y-3"><h4 className="text-sm font-semibold">Last successful APN application</h4><InfoGrid rows={[
          {label:"APN mode",value:apnSnapshot.mode||"Not reported"},{label:"APN",value:apnSnapshot.apn||"Automatic / retained"},
          {label:"Roaming requested",value:apnSnapshot.roaming_requested===true?"On":apnSnapshot.roaming_requested===false?"Off":"Not reported"},
          {label:"Mobile data requested",value:apnSnapshot.mobile_data_requested===true?"On":apnSnapshot.mobile_data_requested===false?"Off":"Not reported"},
          {label:"APN read-back",value:apnSnapshot.apn_readback_verified===true?"Verified":"Not reported"},
        ]}/></div>}
      </section>
      </details>
      <details className="rounded-xl border p-4 text-sm"><summary className="cursor-pointer font-medium">Advanced diagnostics</summary><p className="mt-3 text-xs text-muted-foreground">Raw modem responses for troubleshooting.</p><pre className="mt-3 max-h-72 overflow-auto whitespace-pre-wrap break-all rounded-xl bg-muted p-4">{JSON.stringify({euicc:data?.info,modem:data?.modem,apn:data?.apn},null,2)}</pre></details>
      {pending && <div role="region" aria-label="Confirm eSIM change" className="space-y-3 rounded-xl border border-primary/30 p-4"><p className="text-sm">{description}</p><div className="flex flex-wrap gap-3"><Button disabled={blocked} onClick={() => void act(pending.action, pending.profile, pending.guided)}>Confirm {pending.action === "use" ? "Use eSIM" : pending.action === "enable" ? "profile change" : pending.action === "guide_reboot" ? "reboot" : pending.action === "apn" ? "APN and roaming" : pending.action}</Button><Button variant="outline" disabled={busy} onClick={() => setPending(null)}>Cancel</Button></div></div>}
    </CardContent>
  </Card>;
}
