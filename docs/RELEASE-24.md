# QManager 0.1.35+inseego.24-1

eSIM management now presents labeled information rather than raw JSON and modem command output. The first section shows EID, eUICC readiness, installed profile count and a profile table with name, provider, reported state, ICCID and enable action. A full ICCID is shown when supplied; suffix-only reports remain explicitly labeled as endings.

Active-SIM identity is separate from eUICC/profile identity. It shows the snapshot's slot, ICCID, IMSI, phone number, IMEI, model and firmware. The network section shows carrier, technology, roaming, band, channel bandwidth, validated channel number, PCI, signal and reported IP addresses. Unknown fields remain marked as not reported. If another slot is now selected, the page warns that the snapshot belongs to the previous slot.

The reader parses existing cached modem text, so old snapshots remain readable. New snapshots include their read time and fresh validated radio-provider data. The truncated native NR channel field is never displayed as a full NR-ARFCN. Raw responses remain under collapsed Advanced diagnostics. Last applied APN choices are also labeled instead of dumped as JSON.

Operation state distinguishes starting, the specific running operation, completion and failure. Status refresh failures are visible instead of silently leaving an apparently current working message. The read buttons are labeled Refresh eUICC information and Refresh modem status. Existing profile, guide, download, APN/roaming and workstation-proxy controls remain available.

Validation: TypeScript, production export, presentation-parser checks, 16 isolated eSIM tests, existing proxy/NR/version-guard tests and signed-package checks passed. Browser checks cover labeled EID/ICCID contexts, validated NR channel, hidden raw diagnostics, running-to-failed status changes, and desktop/mobile layouts. UI fixtures use invented identities; no subscriber identities from the connected modem are included in them.

This cumulative signed release accepts `.19-1`, `.20-2`, `.20-3`, `.21-1`, `.22-1` and `.23-2`. Install through System Settings → Software Update → Update CustomGUI. Installation does not power, unlock, switch or activate any SIM.

For source integration, copy `gui/inseego-esim.tsx` and `gui/inseego-sim.tsx` into the frontend components directory and `gui/inseego-esim-info.ts` to `lib/inseego-esim-info.ts`, after applying the existing Inseego integration. Set the frontend version to `0.1.35-inseego.24` and build its static export. The signed runtime overlay includes the matching eSIM reader.
