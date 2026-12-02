"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { authFetch } from "@/lib/auth-fetch";

type UpdateState = {
  success: boolean; enrolled: boolean; current_version: string;
  published_version: string; update_available: boolean; phase: string;
  message: string; detail?: string;
};
const endpoint = "/cgi-bin/quecmanager/system/fx4k_update.sh";

export default function CustomGuiUpdateCard() {
  const [state, setState] = useState<UpdateState | null>(null);
  const [error, setError] = useState("");
  const [submitting, setSubmitting] = useState(false);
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
  return (
    <Card className="rounded-hero border-0 bg-surface shadow-[var(--shadow-whisper)]">
      <CardHeader className="p-7">
        <CardTitle>CustomGUI updates</CardTitle>
        <CardDescription>Check for a signed update and install it on this box.</CardDescription>
      </CardHeader>
      <CardContent className="flex flex-col gap-5 p-7 pt-0">
        <dl className="grid grid-cols-[auto_1fr] gap-x-6 gap-y-2 text-sm">
          <dt>Installed</dt><dd className="font-mono">{state?.current_version || "Reading…"}</dd>
          <dt>Published</dt><dd className="font-mono">{state?.published_version || "Check for updates"}</dd>
        </dl>
        <div role="status" aria-live="polite" className="text-sm text-on-surface-variant">
          {state?.phase === "checking" ? "Checking the signed update feed…" : state?.phase === "installing" ? "Installing CustomGUI… This page will reconnect automatically." : state?.phase === "complete" ? state.message : state?.phase === "failed" ? state.message : state?.published_version ? state.update_available ? "An update is ready to install." : "CustomGUI is up to date." : "Check to see whether a newer version is available."}
        </div>
        {state && !state.enrolled && <p className="text-sm">Enroll this box using the setup guide before installing updates.</p>}
        {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
        <div className="flex flex-wrap gap-3">
          <Button variant="tonal-neutral" disabled={busy || !state?.enrolled} onClick={() => void act("check")}>Check for updates</Button>
          <Button disabled={busy || !state?.enrolled || !state.update_available} onClick={() => void act("install")}>Update CustomGUI</Button>
          {state?.phase === "complete" && <Button variant="tonal-neutral" onClick={() => window.location.reload()}>Reload CustomGUI</Button>}
        </div>
        <a className="text-sm text-primary underline" href="https://github.com/ElReyDeHotspot/Fx4K-Updates/blob/main/docs/UPDATING.md" target="_blank" rel="noreferrer">Setup and recovery guide</a>
      </CardContent>
    </Card>
  );
}
