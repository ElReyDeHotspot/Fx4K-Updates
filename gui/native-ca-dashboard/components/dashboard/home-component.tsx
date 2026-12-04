"use client";

import React from "react";
import { InseegoDeviceMetrics } from "./inseego-metrics";
import { InseegoSpeedtest } from "./inseego-speedtest";
import { InseegoBattery } from "./inseego-battery";
import { motion } from "motion/react";
import { useTranslation } from "react-i18next";
import { cn } from "@/lib/utils";
import { staggerContainer, staggerItem } from "@/lib/motion";
import { Banner } from "@/components/ui/banner";
import { useModemStatus } from "@/hooks/use-modem-status";
import { useConnectionStatus } from "@/lib/reboot/connection";
import { BAND, PAGE_GRID } from "./shapes";
import { DashboardPageHeader } from "./page-header";
import { DashboardStatusRail } from "./status-rail";
import NetworkStatusComponent from "./network-status";
import DeviceStatus from "./device-status";
import { SignalStatusCard } from "./signal-status-card";
import { buildSignalRows, useLiveLteOverlay } from "./signal-rows";
import CarrierAggregationComponent from "./carrier-aggregation";
import { SignalHistoryComponent } from "./signal-history";

const DEFAULT_POLL_MS = 2000;
const POLL_BUFFER_MS = 250; // Small lag past each daemon write to avoid catching a half-written cache

const HomeComponent = () => {
  const { t } = useTranslation("dashboard");
  const [pollInterval, setPollInterval] = React.useState<number>(DEFAULT_POLL_MS);
  const { data, isLoading, isStale, receivedAtMs, error } = useModemStatus({
    pollInterval,
  });
  // Once a sustained outage escalates to "reconnecting", the global banner in
  // app-layout owns the outage; suppress this page-level one so they don't stack.
  const { reconnecting } = useConnectionStatus();

  // Tie poll cadence to the ping daemon's write interval (Connection Sensitivity).
  // history_interval_sec comes straight from the active profile, so this adapts
  // automatically when the user changes Sensitivity in System Settings.
  const daemonIntervalSec = data?.connectivity?.history_interval_sec;
  // Adjust only when the provider's cadence changes, before committing a frame.
  if (daemonIntervalSec && daemonIntervalSec > 0) {
    const next = daemonIntervalSec * 1000 + POLL_BUFFER_MS;
    if (pollInterval !== next) setPollInterval(next);
  }

  const networkType = data?.network?.type ?? "";
  // LTE RSRP / RSRQ / RSSI / SINR at 1 Hz while the LTE card is shown and the live
  // sample is on the same cell; otherwise the 2 s snapshot stands.
  const liveLte = useLiveLteOverlay(
    data?.lte ?? null,
    !isLoading && !!data?.lte && networkType !== "5G-SA",
  );
  const carrierComponents = data?.network?.carrier_components ?? [];

  return (
    // ONE cascade owns the page.
    //
    // This was five independent containers — the hero column, Device
    // Information, Carrier Aggregation, the three-card row and Signal History —
    // each declaring its own initial/animate and so each starting its own clock
    // on mount. Five clocks that begin together are not one choreography; they
    // are five cards arriving at once in three different rhythms, and the
    // symptom was a full-width card popping in fully formed beside neighbours
    // that were still rising.
    //
    // Now: one container, five direct children, 120ms apart. The tail lands at
    // 4 x 120 = 480ms, well inside the poller's measured ~3.7-4.0s cycle, so the
    // entrance is finished long before the first data swap can compete with it.
    // Every nested container below keeps its `variants` and declares NO
    // initial/animate of its own — that is what keeps it on this clock.
    <motion.div
      className={`${PAGE_GRID} home-console`}
      variants={staggerContainer}
      initial="hidden"
      animate="visible"
      aria-live="polite"
      aria-atomic="false"
    >
      {error && !isLoading && !reconnecting && (
        <Banner
          role="stale"
          title={t("alert.modem_unreachable")}
          className={BAND.FULL}
        />
      )}

      {/* Beat 1 — the page heading, and the Radio / Internet / Stale rail that
          now rides in its slot.

          The rail is built HERE rather than inside a card because the three
          chips answer "is the whole thing up?", which is a question about the
          route. Every input they need was already in this component — it hands
          the same four values down to the hero — so moving them up re-fetches
          nothing. */}
      <motion.div className={BAND.FULL} variants={staggerItem}>
        <DashboardPageHeader
          rail={
            <DashboardStatusRail
              data={data?.network ?? null}
              connectivity={data?.connectivity ?? null}
              modemReachable={data?.modem_reachable ?? false}
              isLoading={isLoading}
              isStale={isStale}
            />
          }
        />
      </motion.div>

      {/* Equal-width stacks keep the radio and device panels aligned. */}
      <motion.div className="home-console-columns col-span-full grid grid-cols-1 gap-4 @4xl/main:grid-cols-2" variants={staggerContainer}>
        <motion.div className="grid min-w-0 gap-4" variants={staggerContainer}>
          <motion.div variants={staggerItem}>
            <NetworkStatusComponent
              data={data?.network ?? null}
              modemReachable={data?.modem_reachable ?? false}
              isLoading={isLoading}
            />
          </motion.div>

          <motion.div className={BAND.CARRIERS} variants={staggerContainer}>
            {/* LTE PCC — shown in LTE and NSA modes; spans the row when it is the
                only carrier card (LTE-only, i.e. no NR leg beside it). */}
            {networkType !== "5G-SA" && (
              <motion.div
                variants={staggerItem}
                className={cn(
                  BAND.STRETCH,
                  networkType === "LTE" && "@3xl/main:col-span-2",
                )}
              >
                <SignalStatusCard
                  family="lte"
                  isLoading={isLoading}
                  {...buildSignalRows("lte", data?.lte ?? null, t, liveLte)}
                />
              </motion.div>
            )}

            {/* NR PCC — shown in SA and NSA modes; spans the row when it is the
                only carrier card (5G-SA, i.e. no LTE leg beside it). */}
            {networkType !== "LTE" && (
              <motion.div
                variants={staggerItem}
                className={cn(
                  BAND.STRETCH,
                  networkType === "5G-SA" && "@3xl/main:col-span-2",
                )}
              >
                <SignalStatusCard
                  family="nr"
                  isLoading={isLoading}
                  {...buildSignalRows("nr", data?.nr ?? null, t)}
                />
              </motion.div>
            )}
          </motion.div>
        </motion.div>

        {/* Device Information heads the right column, on the same beat as the
            hero heading the left one. */}
        <motion.div className="grid min-w-0 content-start gap-4" variants={staggerItem}>
          <DeviceStatus
            data={data?.device ?? null}
            isLoading={isLoading}
            modemReachable={data?.modem_reachable ?? false}
          />
          <InseegoBattery />
          <InseegoSpeedtest />
        </motion.div>
      </motion.div>

      <motion.div className={BAND.FULL} variants={staggerItem}>
        <CarrierAggregationComponent carriers={carrierComponents} networkType={networkType} isLoading={isLoading}
          nativeDetails={data?.carrier_aggregation}
          nrDetails={data?.nr_carrier_aggregation}
          isStale={isStale || data?.platform?.qmi_available===false} receivedAtMs={receivedAtMs}
          incompleteNr={networkType.includes("5G") && data?.platform?.nr_secondary_detail_reported===false}/>
      </motion.div>
      <motion.div className="col-span-full grid grid-cols-1 gap-4 @3xl/main:grid-cols-2" variants={staggerItem}>
        <InseegoDeviceMetrics device={data?.device??null} reachable={data?.modem_reachable??false}/>
        <SignalHistoryComponent source="serving"/>
      </motion.div>
    </motion.div>
  );
};

export default HomeComponent;
