"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { authFetch } from "@/lib/auth-fetch";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

type Action = "info" | "status" | "power" | "unlock" | "download" | "enable" | "apn" | "proxy_check" | "guide_start" | "guide_reboot" | "guide_use_existing" | "guide_finish" | "guide_cancel";
type Profile = { profile_id: number; name?: string; state?: string | number; iccid_suffix?: string };
type Reply = { success: boolean; detail?: string; agent_available: boolean; info: unknown; guide?: { step: string }; apn?: unknown; modem?: unknown; job: { phase?: string; action?: string; message?: string } };
const endpoint = "/cgi-bin/quecmanager/cellular/inseego_esim.sh";

function profilesIn(value: unknown): Profile[] {
  const found = new Map<number, Profile>();
  const walk = (item: unknown, depth: number) => {
    if (!item || typeof item !== "object" || depth > 12) return;
    const record = item as Record<string, unknown>;
    const id = Number(record.profile_id);
    if (Number.isInteger(id) && id > 0 && id <= 65535) found.set(id, { profile_id: id, name: typeof record.name === "string" ? record.name : undefined, state: typeof record.state === "string" || typeof record.state === "number" ? record.state : undefined, iccid_suffix: typeof record.iccid_suffix === "string" ? record.iccid_suffix : undefined });
    Object.values(item).forEach(child => walk(child, depth + 1));
  };
  walk(value, 0);
  return [...found.values()];
}

export default function InseegoEsim() {
  const [data, setData] = useState<Reply>();
  const [error, setError] = useState("");
  const [lpa, setLpa] = useState("");
  const [route, setRoute] = useState("direct");
  const [apnMode, setApnMode] = useState("auto");
  const [apn, setApn] = useState("");
  const [roaming, setRoaming] = useState(false);
  const [mobileData, setMobileData] = useState(true);
  const [roamGuard, setRoamGuard] = useState(false);
  const [pending, setPending] = useState<{ action: Action; profile?: number; guided?: boolean } | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const inFlight = useRef(false);
  const alive = useRef(true);
  const busy = submitting || data?.job.phase === "running";
  const blocked = busy || !data?.agent_available;
  const profiles = profilesIn(data?.info);
  const guideStep = data?.guide?.step || "idle";
  const guideActive = guideStep !== "idle" && guideStep !== "complete";
  const formBlocked = blocked || pending !== null;
  const guideInstructions: Record<string, string> = {
    unlock: "Step 1: Verify / unlock eSIM access. Read-back will determine whether one reboot is required.",
    reboot: "Step 2: Reboot once to apply the unlock. Progress is saved on the router. After reconnecting, return here to continue.",
    power: "Step 3: Power on the slot 2 eUICC. The guide waits until it reports ready.",
    download: "Step 4: Choose the download route and enter an activation code below, or use an already installed profile.",
    enable: "Step 5: Choose the profile you want from the reported list and enable it.",
    apn: "Step 6: Choose the carrier APN, roaming and mobile-data settings below, then apply them.",
    finish: "Step 7: Use the SIM controls above to select SIM 2 and wait for it to become active, then finish setup.",
    complete: "Setup complete. Refresh modem status to review cellular attachment, signal and addresses.",
  };
  const refresh = useCallback(async () => {
    const response = await authFetch(endpoint, { cache: "no-store" });
    const next: Reply = await response.json();
    if (!response.ok || !next.success) throw new Error(next.detail || "Could not read eSIM status.");
    if (alive.current && !inFlight.current) { setData(next); setError(""); }
  }, []);
  useEffect(() => {
    alive.current = true;
    void refresh().catch((e: Error) => { if (alive.current) setError(e.message); });
    const timer = setInterval(() => { void refresh().catch(() => {}); }, 2500);
    return () => { alive.current = false; clearInterval(timer); };
  }, [refresh]);
  async function act(action: Action, profile?: number, guided = false) {
    if (inFlight.current || busy) return;
    inFlight.current = true; setSubmitting(true); setError(""); setPending(null);
    try {
      const response = await authFetch(endpoint, {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ action, confirmed: true, guided, ...(action === "download" ? { lpa, download_route: route } : {}), ...(action === "enable" ? { profile_id: profile } : {}), ...(action === "apn" ? { apn_mode: apnMode, apn, roaming, mobile_data: mobileData, simbase_roam_guard: apnMode === "simbase" && roamGuard } : {}) }),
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
    ? `Apply ${apnMode === "auto" ? "automatic APN" : apnMode === "simbase" ? "Simbase APN (simbase.us)" : `custom APN (${apn})`}, roaming ${roaming ? "on" : "off"}, and mobile data ${mobileData ? "on" : "off"}? This updates profile 1 for custom/Simbase APNs and may interrupt data. ${apnMode === "simbase" && roamGuard ? "The Simbase RoamGuard preset also replaces the modem’s eight roaming-guard settings." : "RoamGuard settings are retained."}`
    : pending?.action === "unlock"
    ? "Unlock writes the modem’s eSIM access setting once. A newly unlocked modem needs a reboot before eSIM access works. This button does not reboot it."
    : pending?.action === "power"
    ? "This cycles power to the slot 2 eUICC and may interrupt cellular data. Power is not retained after a reboot."
    : pending?.action === "download"
    ? `Download this profile through ${route === "workstation" ? "the workstation USB proxy" : "the router’s Internet connection"}? The activation code may be single use. A completed download does not automatically enable the profile.`
    : `Enable profile ${pending?.profile}? This replaces the currently enabled eSIM profile and may disconnect cellular data. To return to a factory profile, select it from the reported profile list.`;
  return <Card className="border-primary/15" id="esim">
    <CardHeader><CardTitle>eSIM management</CardTitle><CardDescription>Manage the slot 2 eUICC from QManager. Use a local connection while changing profiles.</CardDescription></CardHeader>
    <CardContent className="space-y-5">
      {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
      {data && !data.agent_available && <p role="alert">modem-agent is missing. Install the next signed CustomGUI update to add it.</p>}
      <section aria-labelledby="esim-guide-title" className="space-y-3 rounded-xl border border-primary/30 p-4">
        <h3 id="esim-guide-title" className="font-semibold">Guided full setup</h3>
        <p className="text-sm">Unlock, reboot if needed, power, download or choose a profile, enable it, configure APN/roaming, and verify SIM 2. Each modem change requires your confirmation. Progress survives a reboot; activation codes are never saved with it.</p>
        {guideInstructions[guideStep] && <p role="status" className="text-sm font-medium">{guideInstructions[guideStep]}</p>}
        <div className="flex flex-wrap gap-3">
          {!guideActive && <Button disabled={blocked} onClick={() => void act("guide_start")}>{guideStep === "complete" ? "Restart guided setup" : "Start guided setup"}</Button>}
          {guideStep === "unlock" && <Button disabled={blocked} onClick={() => setPending({ action: "unlock", guided: true })}>Verify / unlock and continue</Button>}
          {guideStep === "reboot" && <Button disabled={blocked} onClick={() => setPending({ action: "guide_reboot", guided: true })}>Reboot and resume setup</Button>}
          {guideStep === "power" && <Button disabled={blocked} onClick={() => setPending({ action: "power", guided: true })}>Power on and continue</Button>}
          {guideStep === "download" && <Button variant="outline" disabled={blocked} onClick={() => void act("guide_use_existing", undefined, true)}>Use an installed profile</Button>}
          {guideStep === "finish" && <Button disabled={blocked} onClick={() => void act("guide_finish", undefined, true)}>Verify SIM 2 and finish</Button>}
          {guideActive && <Button variant="outline" disabled={blocked} onClick={() => void act("guide_cancel")}>Close guide</Button>}
        </div>
      </section>
      <p className="text-sm text-muted-foreground">First setup: unlock once, reboot if instructed, power on the eUICC, then refresh profiles. After each reboot, power on the eUICC again. Use the SIM controls above to select SIM 2.</p>
      <div className="flex flex-wrap gap-3">
        <Button variant="outline" disabled={blocked} onClick={() => void act("info")}>Refresh profiles</Button>
        <Button variant="outline" disabled={blocked} onClick={() => setPending({ action: "power", guided: guideStep === "power" })}>Power on eUICC</Button>
        <Button variant="outline" disabled={blocked} onClick={() => setPending({ action: "unlock", guided: guideStep === "unlock" })}>Verify / unlock eSIM access</Button>
        <Button variant="outline" disabled={blocked} onClick={() => void act("status")}>Refresh modem status</Button>
      </div>
      <p role="status" aria-live="polite" className={data?.job.phase === "failed" ? "text-sm text-destructive" : "text-sm"}>{submitting ? "Starting operation…" : data?.job.message || "Refresh profiles to read the EID and installed eSIMs."}</p>
      {profiles.length > 0 && <ul className="space-y-3">{profiles.map(profile => <li key={profile.profile_id} className="flex flex-wrap items-center justify-between gap-3 rounded-xl border p-4"><div><p className="font-medium">{profile.name || `Profile ${profile.profile_id}`}</p><p className="text-sm text-muted-foreground">Profile {profile.profile_id} · State: {String(profile.state ?? "Not reported")}{profile.iccid_suffix ? ` · ICCID ending ${profile.iccid_suffix}` : ""}</p></div><Button disabled={blocked} onClick={() => setPending({ action: "enable", profile: profile.profile_id, guided: guideStep === "enable" })}>Enable profile {profile.profile_id}</Button></li>)}</ul>}
      {data?.info != null && <details className="text-sm"><summary className="cursor-pointer">EID and eUICC details</summary><pre className="mt-3 max-h-72 overflow-auto whitespace-pre-wrap break-all rounded-xl bg-muted p-4">{JSON.stringify(data.info, null, 2)}</pre></details>}
      {data?.modem != null && <details className="text-sm"><summary className="cursor-pointer">Modem / SIM status</summary><pre className="mt-3 max-h-72 overflow-auto whitespace-pre-wrap break-all rounded-xl bg-muted p-4">{JSON.stringify(data.modem, null, 2)}</pre></details>}
      <section aria-labelledby="esim-download-title" className="space-y-3 border-t pt-5">
        <h3 id="esim-download-title" className="font-semibold">Download route</h3>
        <Select value={route} onValueChange={setRoute} disabled={formBlocked}><SelectTrigger aria-label="eSIM download route" className="w-full"><SelectValue /></SelectTrigger><SelectContent><SelectItem value="direct">Router Internet</SelectItem><SelectItem value="workstation">Workstation USB proxy</SelectItem></SelectContent></Select>
        {route === "workstation" && <div className="space-y-3 rounded-xl bg-muted/40 p-4 text-sm"><p>Connect the router over USB ADB to a computer with Internet. Download and extract the helper, then run <code>Start-eSIM-Proxy.cmd</code> on Windows. Keep it open through the download. The helper starts a loopback proxy and sets ADB reverse forwarding; this page cannot launch a Windows program.</p><div className="flex flex-wrap gap-3"><a className="underline" href="/tools/esim-workstation-proxy.zip" download>Download workstation proxy kit</a><Button variant="outline" disabled={blocked} onClick={() => void act("proxy_check")}>Check proxy</Button></div></div>}
        <label htmlFor="esim-lpa" className="text-sm font-medium">Activation code</label><Input id="esim-lpa" type="password" autoComplete="off" spellCheck={false} placeholder="LPA:1$smdp-address$activation-code" value={lpa} disabled={formBlocked} onChange={event => setLpa(event.target.value)} />
        <p className="text-sm text-muted-foreground">Codes are cleared after the request is accepted and are not saved in guide progress or job history.</p><Button disabled={blocked || !/^LPA:1\$[^\s$]+\$\S+$/.test(lpa)} onClick={() => setPending({ action: "download", guided: guideStep === "download" })}>Download eSIM</Button>
      </section>
      <section aria-labelledby="esim-apn-title" id="esim-apn" className="space-y-4 border-t pt-5">
        <h3 id="esim-apn-title" className="font-semibold">APN and roaming</h3>
        <Select value={apnMode} onValueChange={setApnMode} disabled={formBlocked}><SelectTrigger aria-label="APN mode" className="w-full"><SelectValue /></SelectTrigger><SelectContent><SelectItem value="auto">Automatic APN</SelectItem><SelectItem value="simbase">Simbase (simbase.us)</SelectItem><SelectItem value="custom">Custom APN</SelectItem></SelectContent></Select>
        {apnMode === "custom" && <div className="space-y-2"><label htmlFor="esim-apn-value" className="text-sm">Carrier APN</label><Input id="esim-apn-value" value={apn} maxLength={100} autoComplete="off" disabled={formBlocked} onChange={event => setApn(event.target.value)} /></div>}
        <label className="flex items-center gap-3 text-sm"><input type="checkbox" checked={roaming} disabled={formBlocked} onChange={event => { setRoaming(event.target.checked); if (!event.target.checked) setRoamGuard(false); }} />Enable data roaming</label>
        <label className="flex items-center gap-3 text-sm"><input type="checkbox" checked={mobileData} disabled={formBlocked} onChange={event => setMobileData(event.target.checked)} />Enable mobile data</label>
        {apnMode === "simbase" && <label className="flex items-start gap-3 text-sm"><input className="mt-1" type="checkbox" checked={roamGuard} disabled={formBlocked || !roaming} onChange={event => setRoamGuard(event.target.checked)} /><span>Apply the eSIM app’s Simbase RoamGuard preset. This enables international roaming and replaces all eight roaming-guard settings.</span></label>}
        <p className="text-sm text-muted-foreground">Custom and Simbase APNs replace profile 1 with an IPv4/IPv6 profile and no APN username/password. Automatic APN retains the saved profile. Use the carrier’s requirements; roaming can incur charges. These are draft choices, not a live reading.</p>
        <Button disabled={blocked || (apnMode === "custom" && !/^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*$/.test(apn))} onClick={() => setPending({ action: "apn", guided: guideStep === "apn" })}>Apply APN and roaming</Button>
        {data?.apn != null && <details className="text-sm"><summary className="cursor-pointer">Last successful APN application</summary><pre className="mt-3 overflow-auto whitespace-pre-wrap break-all rounded-xl bg-muted p-4">{JSON.stringify(data.apn, null, 2)}</pre></details>}
      </section>
      {pending && <div role="region" aria-label="Confirm eSIM change" className="space-y-3 rounded-xl border border-primary/30 p-4"><p className="text-sm">{description}</p><div className="flex flex-wrap gap-3"><Button disabled={blocked} onClick={() => void act(pending.action, pending.profile, pending.guided)}>Confirm {pending.action === "enable" ? "profile change" : pending.action === "guide_reboot" ? "reboot" : pending.action === "apn" ? "APN and roaming" : pending.action}</Button><Button variant="outline" disabled={busy} onClick={() => setPending(null)}>Cancel</Button></div></div>}
    </CardContent>
  </Card>;
}
