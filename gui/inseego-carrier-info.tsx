"use client";

import { useEffect, useState } from "react";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { authFetch } from "@/lib/auth-fetch";

type Carrier = { type: string; technology: string; band: string; earfcn: number | null; pci: number | null; bandwidth_mhz: number | null; rsrp: number | null };
type Status = { network: { type: string; nr_ca_active: boolean | null; nr_ca_count: number; carrier_components: Carrier[]; total_bandwidth_mhz: number | null }; nr_carrier_aggregation?: {rrc_state: string; configuration_detail_reported?: boolean; configuration_age_seconds?: number | null} };
export default function InseegoCarrierInfo() {
  const [status, setStatus] = useState<Status | null>(null);
  const [error, setError] = useState("");
  useEffect(() => {
    let active = true;
    const refresh = async () => {
      try {
        const response = await authFetch("/cgi-bin/quecmanager/inseego.sh?view=status", {cache:"no-store"});
        const result = await response.json();
        if (!response.ok || !result.success) throw new Error("Could not read carrier information.");
        if (active) {setStatus(result.status);setError("");}
      } catch (e) {if (active) setError(e instanceof Error ? e.message : "Could not read carrier information.");}
    };
    void refresh();const timer = setInterval(() => void refresh(),2500);
    return () => {active=false;clearInterval(timer);};
  }, []);
  const n = status?.network;
  const show = (v: number | null | undefined, unit="") => v === null || v === undefined ? "—" : `${v}${unit}`;
  return <Card>
    <CardHeader><CardTitle>Carrier aggregation</CardTitle><CardDescription>Live serving carriers. Secondary carriers can change during a speedtest.</CardDescription></CardHeader>
    <CardContent className="space-y-4">
      <div className="flex flex-wrap gap-5 text-sm" role="status" aria-live="polite">
        <span>{n?.type || "Reading…"}</span>
        <strong>{n?.nr_ca_active === true ? "NR CA on" : n?.nr_ca_active === false ? "NR CA off" : "NR CA unknown"}</strong>
        <span>{n ? `${n.nr_ca_count} NR serving ${n.nr_ca_count===1 ? "carrier" : "carriers"}` : ""}</span>
        <span>{status?.nr_carrier_aggregation?.configuration_detail_reported ? "Configured channel bandwidth" : "Total bandwidth"}: {show(n?.total_bandwidth_mhz," MHz")}</span>
      </div>
      <div className="overflow-x-auto"><table className="w-full text-left text-sm">
        <caption className="sr-only">Serving carrier information</caption>
        <thead><tr>{["Role","Band","ARFCN","PCI","Bandwidth","RSRP"].map(x=><th key={x} className="p-2 font-medium">{x}</th>)}</tr></thead>
        <tbody>{(n?.carrier_components || []).map(c=><tr key={`${c.technology}-${c.earfcn}`} className="border-t">
          <td className="p-2">{c.type === "PCC" ? "Primary" : "Secondary"}</td><td className="p-2">{c.band === "NR" ? "NR · band not reported" : c.band}</td>
          <td className="p-2 font-mono">{show(c.earfcn)}</td><td className="p-2">{show(c.pci)}</td><td className="p-2">{show(c.bandwidth_mhz," MHz")}</td><td className="p-2">{show(c.rsrp," dBm")}</td>
        </tr>)}</tbody>
      </table></div>
      <p className="text-sm text-muted-foreground">A dash means the modem did not report that value. NR CA reflects multiple serving frequencies while connected; individual secondary activation is unavailable. Reported secondary widths describe configured channels, not instantaneous scheduling.</p>
      {status?.nr_carrier_aggregation?.configuration_detail_reported && <p className="text-xs text-muted-foreground">Last reported configuration, revalidated against the current SIM, serving cell and frequencies. Report age: {show(status.nr_carrier_aggregation.configuration_age_seconds," seconds")}.</p>}
      {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
      <a className="text-sm underline" href="/dashboard/">Open dashboard speedtest</a>
    </CardContent>
  </Card>;
}
