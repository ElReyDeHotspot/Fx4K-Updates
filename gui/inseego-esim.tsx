"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { authFetch } from "@/lib/auth-fetch";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";

type Action = "info" | "power" | "unlock" | "download" | "enable";
type Profile = { profile_id: number; name?: string; state?: string | number; iccid_suffix?: string };
type Reply = { success: boolean; detail?: string; agent_available: boolean; info: unknown; job: { phase?: string; action?: string; message?: string } };
const endpoint = "/cgi-bin/quecmanager/cellular/inseego_esim.sh";

function profilesIn(value: unknown): Profile[] {
  const found = new Map<number, Profile>();
  const walk = (item: unknown, depth: number) => {
    if (!item || typeof item !== "object" || depth > 12) return;
    const record = item as Record<string, unknown>;
    const id = Number(record.profile_id);
    if (Number.isInteger(id) && id > 0 && id <= 65535) found.set(id, record as Profile);
    Object.values(item).forEach(child => walk(child, depth + 1));
  };
  walk(value, 0);
  return [...found.values()];
}

export default function InseegoEsim() {
  const [data, setData] = useState<Reply>();
  const [error, setError] = useState("");
  const [lpa, setLpa] = useState("");
  const [pending, setPending] = useState<{ action: Action; profile?: number } | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const inFlight = useRef(false);
  const alive = useRef(true);
  const busy = submitting || data?.job.phase === "running";
  const blocked = busy || !data?.agent_available;
  const profiles = profilesIn(data?.info);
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
  async function act(action: Action, profile?: number) {
    if (inFlight.current || busy) return;
    inFlight.current = true; setSubmitting(true); setError(""); setPending(null);
    try {
      const response = await authFetch(endpoint, {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ action, confirmed: true, ...(action === "download" ? { lpa } : {}), ...(action === "enable" ? { profile_id: profile } : {}) }),
      });
      const next: Reply = await response.json();
      if (!response.ok || !next.success) throw new Error(next.detail || "Could not start the eSIM operation.");
      if (alive.current) { setData(next); if (action === "download") setLpa(""); }
    } catch (e) { if (alive.current) setError(e instanceof Error ? e.message : "Could not start the eSIM operation."); }
    finally { inFlight.current = false; if (alive.current) setSubmitting(false); }
  }
  const description = pending?.action === "unlock"
    ? "Unlock writes the modem’s eSIM access setting once. A newly unlocked modem needs a reboot before eSIM access works. This button does not reboot it."
    : pending?.action === "power"
    ? "This cycles power to the slot 2 eUICC and may interrupt cellular data. Power is not retained after a reboot."
    : pending?.action === "download"
    ? "Download this profile using the router’s Internet connection. The activation code may be single use. A completed download does not automatically enable the profile."
    : `Enable profile ${pending?.profile}? This replaces the currently enabled eSIM profile and may disconnect cellular data. To return to a factory profile, select it from the reported profile list.`;
  return <Card className="border-primary/15" id="esim">
    <CardHeader><CardTitle>eSIM management</CardTitle><CardDescription>Manage the slot 2 eUICC from QManager. Use a local connection while changing profiles.</CardDescription></CardHeader>
    <CardContent className="space-y-5">
      {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
      {data && !data.agent_available && <p role="alert">modem-agent is missing. Install the next signed CustomGUI update to add it.</p>}
      <p className="text-sm text-muted-foreground">First setup: unlock once, reboot if instructed, power on the eUICC, then refresh profiles. After each reboot, power on the eUICC again. Use the SIM controls above to select SIM 2.</p>
      <div className="flex flex-wrap gap-3">
        <Button variant="outline" disabled={blocked} onClick={() => void act("info")}>Refresh profiles</Button>
        <Button variant="outline" disabled={blocked} onClick={() => setPending({ action: "power" })}>Power on eUICC</Button>
        <Button variant="outline" disabled={blocked} onClick={() => setPending({ action: "unlock" })}>Unlock eSIM access</Button>
      </div>
      <p role="status" aria-live="polite" className={data?.job.phase === "failed" ? "text-sm text-destructive" : "text-sm"}>{submitting ? "Starting operation…" : data?.job.message || "Refresh profiles to read the EID and installed eSIMs."}</p>
      {profiles.length > 0 && <ul className="space-y-3">{profiles.map(profile => <li key={profile.profile_id} className="flex flex-wrap items-center justify-between gap-3 rounded-xl border p-4"><div><p className="font-medium">{profile.name || `Profile ${profile.profile_id}`}</p><p className="text-sm text-muted-foreground">Profile {profile.profile_id} · State: {String(profile.state ?? "Not reported")}{profile.iccid_suffix ? ` · ICCID ending ${profile.iccid_suffix}` : ""}</p></div><Button disabled={blocked} onClick={() => setPending({ action: "enable", profile: profile.profile_id })}>Enable profile {profile.profile_id}</Button></li>)}</ul>}
      {data?.info != null && <details className="text-sm"><summary className="cursor-pointer">EID and eUICC details</summary><pre className="mt-3 max-h-72 overflow-auto whitespace-pre-wrap break-all rounded-xl bg-muted p-4">{JSON.stringify(data.info, null, 2)}</pre></details>}
      <div className="space-y-3 border-t pt-5"><label htmlFor="esim-lpa" className="text-sm font-medium">Activation code</label><Input id="esim-lpa" type="password" autoComplete="off" spellCheck={false} placeholder="LPA:1$smdp-address$activation-code" value={lpa} disabled={blocked} onChange={event => setLpa(event.target.value)} /><p className="text-sm text-muted-foreground">The router needs Internet access for downloads. Codes are cleared after the request is accepted and are not saved in job history.</p><Button disabled={blocked || !/^LPA:1\$[^\s$]+\$\S+$/.test(lpa)} onClick={() => setPending({ action: "download" })}>Download eSIM</Button></div>
      {pending && <div role="region" aria-label="Confirm eSIM change" className="space-y-3 rounded-xl border border-primary/30 p-4"><p className="text-sm">{description}</p><div className="flex flex-wrap gap-3"><Button disabled={blocked} onClick={() => void act(pending.action, pending.profile)}>Confirm {pending.action === "enable" ? "profile change" : pending.action}</Button><Button variant="outline" disabled={busy} onClick={() => setPending(null)}>Cancel</Button></div></div>}
    </CardContent>
  </Card>;
}
