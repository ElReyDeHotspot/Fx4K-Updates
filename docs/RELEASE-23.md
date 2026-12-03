# QManager 0.1.35+inseego.23-2

SIM Selection now has four primary actions: **Select Slot1**, **Select Slot2**, **Setup eSIM**, and **Power off eSIM**. Setup opens its controls on demand. Automatic selection, startup criteria and failback policy remain under Advanced SIM settings.

Both slot buttons represent physical SIM slots. Slot2 is shared with the eUICC while eSIM is enabled. Power off eSIM sends the native `uim_enable_esim 0` request; it neither locks a physical slot nor selects Slot1. Installed profiles remain on the eUICC. The action requires confirmation and uses the existing authenticated background worker and network-operation lock. The UI reports acceptance of the power-off request, rather than claiming independently measured power state. The existing power-on action can enable the eUICC again.

An inactive, detected card can report an error and no IMSI until selected. The old interface disabled its button, and the server rejected it as not ready. The new interface distinguishes selectable from initialized. A validated native slot switch initializes cards that do not yet have an identity; initialized cards retain the existing IMSI-based selection. Absent cards, concurrent switches and automatic-selection conflicts remain guarded. Selecting a slot first confirms manual selection. The connected FX4210 was returned from Slot2 to Slot1 and subsequently reported SIM_READY and connected.

## NR carrier details

A bounded private NAS BWP observer now receives configuration indications, validates every nested field, and atomically saves a local snapshot. It does not change radio preferences, NV, DIAG masks or global logging. One observer holds the private file lock for at most 60 seconds; the poller restarts it as needed. Configuration older than 15 seconds, from another primary ARFCN/PCI, or with duplicate frequencies is discarded.

Fresh configuration is matched to the modem's current NR serving-frequency list. The secondary band and PCI are reported directly; FR1 channel bandwidth is derived from the reported SCS and carrier PRB count using [ETSI TS 138 104 table 5.3.2-1](https://www.etsi.org/deliver/etsi_TS/138100_138199/138104/16.21.00_60/ts_138104v162100p.pdf). Unknown mappings stay unknown. No neighbor cell is promoted to a serving carrier. The dashboard labels these widths as configured channel bandwidth; they do not establish instantaneous scheduling or individual secondary activation.

The connected modem supplied 24 BWP indications, including a 20 MHz N25 primary and two 50 MHz N41 secondaries. The native observer reproduced these fields on the device. Secondary RSRP/RSRQ/SINR remain unknown because no matching measurement was reported. Configuration may remain unavailable until the modem emits an indication.

The dashboard no longer lets the separate LTE-only CA query override valid NR CA state. Partial bandwidth sums are unknown rather than displayed as totals. Unknown widths use equal visual segments. Learning a band's name updates the existing carrier instead of briefly duplicating it.

## Validation and update

TypeScript and production export passed. Browser tests covered the four controls, initializing an inactive card, opening/closing setup, cancelling/confirming power off without changing slots, and the mobile layout. Mocked SIM/eSIM checks cover the native fallback and power-off guards. NR tests cover captured wire layouts, truncations, malformed arrays, matching identities, stale/future/absent configuration, neighbors and incomplete totals. Existing eSIM, proxy, NR and signed-package checks were retained.

This cumulative signed package accepts enrolled `.19-1`, `.20-2`, `.20-3`, `.21-1` and `.22-1` installations. Update through **System Settings → Software Update → Update CustomGUI**. The application update does not activate, download or switch an eSIM, change bands, or change TTL/HL settings.
