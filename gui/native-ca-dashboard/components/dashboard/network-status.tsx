"use client";

import NetworkModeControls from "@/components/network-mode-controls";
import React from "react";
import { motion } from "motion/react";
import { useTranslation } from "react-i18next";
import { Card, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { staggerRows, staggerRowItem } from "@/lib/motion";
import { SwapLabel } from "@/components/ui/swap-label";
import { MaterialSymbol } from "@/components/ui/material-symbol";
import { CardSimIcon, Plane } from "lucide-react";
import { MdOutline5G, Md4gMobiledata, Md4gPlusMobiledata, Md3gMobiledata } from "react-icons/md";
import type { NetworkStatus, ServiceStatus } from "@/types/modem-status";
import { ORB } from "./shapes";
import "./network-status.css";

interface NetworkStatusComponentProps {
  data: NetworkStatus | null;
  modemReachable: boolean;
  isLoading: boolean;
}

// --- Helper: Determine network icon & label keys from type + CA status ---
// Returns dashboard-namespace keys (network.*); the component resolves them via
// t() so these stay pure, hook-free helpers. Glyphs inherit `currentColor` from
// the orb so the same icon works on a filled and a container surface.
function getNetworkDisplay(
  type: string,
  caActive: boolean,
  nrCaActive: boolean,
) {
  switch (type) {
    case "5G-NSA":
      return {
        icon: <MdOutline5G className={ORB.GLYPH} />,
        labelKey: "network.signal_5g",
        sublabelKey: nrCaActive ? "network.signal_5g_lte_nrca" : "network.signal_5g_lte",
        hasNetwork: true,
      };
    case "5G-SA":
      return {
        icon: <MdOutline5G className={ORB.GLYPH} />,
        labelKey: "network.signal_5g",
        sublabelKey: nrCaActive ? "network.signal_sa_nrca" : "network.signal_sa",
        hasNetwork: true,
      };
    case "LTE":
      return caActive
        ? {
            icon: <Md4gPlusMobiledata className={ORB.GLYPH} />,
            labelKey: "network.signal_lte_plus",
            sublabelKey: "network.ca_4g",
            hasNetwork: true,
          }
        : {
            icon: <Md4gMobiledata className={ORB.GLYPH} />,
            labelKey: "network.signal_lte",
            sublabelKey: "network.connected_4g",
            hasNetwork: true,
          };
    default:
      return {
        icon: <Md3gMobiledata className={ORB.GLYPH} />,
        labelKey: "network.signal_generic",
        sublabelKey: "network.no_signal",
        hasNetwork: false,
      };
  }
}

// --- Helper: Service status label key ---
function getServiceLabelKey(status: ServiceStatus) {
  switch (status) {
    case "optimal":
      return "network.service_optimal";
    case "connected":
      return "network.service_connected";
    case "limited":
      return "network.service_limited";
    case "no_service":
      return "network.service_no_service";
    case "searching":
      return "network.service_searching";
    case "sim_error":
      return "network.service_sim_error";
    default:
      return "network.service_unknown";
  }
}

function ConsoleLabel({ title, subtitle }: { title: string; subtitle: string }) {
  return <div className="network-console-label">
    <SwapLabel swapKey={title} className="justify-center font-semibold">{title}</SwapLabel>
    <SwapLabel swapKey={subtitle} className="justify-center text-xs">{subtitle}</SwapLabel>
  </div>;
}

export default function NetworkStatusComponent({ data, modemReachable, isLoading }: NetworkStatusComponentProps) {
  const { t } = useTranslation("dashboard");
  const unreachable = !modemReachable;
  const isAirplaneMode = !unreachable && (data?.cfun === 0 || data?.cfun === 4);
  const serviceStatus = data?.service_status ?? "unknown";
  const display = getNetworkDisplay(data?.type ?? "", data?.ca_active ?? false, data?.nr_ca_active ?? false);
  const active = !isLoading && !unreachable && !isAirplaneMode && (serviceStatus === "optimal" || serviceStatus === "connected");
  const state = isLoading || unreachable ? "unknown" : isAirplaneMode ? "off" : active ? "ok" : serviceStatus === "searching" || serviceStatus === "limited" ? "warn" : "fail";
  const statusLabel = isLoading ? t("network.console_loading") : unreachable ? t("network.unreachable") : isAirplaneMode ? t("network.radio_off") : t(getServiceLabelKey(serviceStatus));
  const verdictIcon = state === "unknown" ? "help" : state === "off" ? "power_settings_new" : state === "ok" ? "check" : state === "warn" ? "warning" : "priority_high";

  return <Card className="network-console" data-state={state}>
    <div className="network-console-grid" aria-hidden="true" />
    <CardHeader className="network-console-header">
      <div className="min-w-0">
        <p className="network-console-eyebrow">{t("network.console_eyebrow")}</p>
        <CardTitle className="text-lg font-semibold tracking-tight">{t("network.title")}</CardTitle>
        <CardDescription className="network-console-description">
          {unreachable && !isLoading ? t("network.description_unreachable") : t("network.description")}
        </CardDescription>
      </div>
      <span className="network-console-verdict"><span aria-hidden="true" />{statusLabel}</span>
    </CardHeader>
    {isLoading ? <div className="network-console-nodes">
      {[0, 1, 2].map(index => <div key={index} className="network-console-node">
        <Skeleton className="network-console-dial rounded-full" />
        <Skeleton className="mt-4 h-4 w-16" /><Skeleton className="mt-2 h-3 w-20" />
      </div>)}
    </div> : <motion.div className="network-console-nodes" variants={staggerRows}>
      <div className="network-console-link" aria-hidden="true" />
      <motion.div variants={staggerRowItem} className="network-console-node">
        <div className="network-console-dial" data-muted={unreachable || isAirplaneMode || !display.hasNetwork}>
          <span className="network-console-ticks" aria-hidden="true" />
          {unreachable ? <MaterialSymbol name="signal_cellular_off" size={46} /> : isAirplaneMode ? <Plane size={40} strokeWidth={1.25} /> : display.icon}
        </div>
        <ConsoleLabel title={unreachable ? t("network.signal_generic") : isAirplaneMode ? t("network.airplane_mode") : t(display.labelKey)} subtitle={unreachable ? t("network.unreachable") : isAirplaneMode ? t("network.radio_off") : t(display.sublabelKey)} />
      </motion.div>
      <motion.div variants={staggerRowItem} className="network-console-node">
        <div className="network-console-dial" data-muted={unreachable || isAirplaneMode}>
          <span className="network-console-ticks" aria-hidden="true" />
          {isAirplaneMode ? <Plane size={40} strokeWidth={1.25} /> : <CardSimIcon size={40} strokeWidth={1.25} />}
        </div>
        <ConsoleLabel title={unreachable ? t("network.sim_generic") : t("network.sim_label", { slot: data?.sim_slot ?? 1 })} subtitle={unreachable ? t("network.unreachable") : isAirplaneMode ? t("network.airplane_mode") : data?.carrier || t("network.no_carrier")} />
      </motion.div>
      <motion.div variants={staggerRowItem} className="network-console-node network-console-service">
        <div className="network-console-dial" data-active={active}>
          <span className="network-console-orbit" aria-hidden="true" />
          <SwapLabel swapKey={state} className="justify-center"><MaterialSymbol name={verdictIcon} size={42} /></SwapLabel>
        </div>
        <ConsoleLabel title={isAirplaneMode ? t("network.standby_label") : t("network.service_label")} subtitle={statusLabel} />
      </motion.div>
    </motion.div>}
    <NetworkModeControls />
  </Card>;
}
