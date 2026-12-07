# 0.1.35+inseego.28-2

An enabled eSIM previously still required separate eUICC power, SIM-slot selection and manual Internet checks. The new **Use eSIM** action performs these steps together, then reports the connection result.

## Using an installed profile

Open **Setup eSIM**, choose **Use eSIM** beside the desired profile, and confirm. QManager checks eUICC readiness, turns it on only if necessary, selects Slot2 in manual mode, enables the selected profile only if it is not already active, confirms the modem has loaded that profile's ICCID, and checks HTTPS over the actual IPv4/IPv6 cellular interfaces. An already connected profile offers **Check connection**. The result clearly separates working, unavailable and failed protocol families; one working family is sufficient for success.

The former power action now prepares Slot2 before waiting for eUICC readiness and avoids the old power-off/power-on cycle. This addresses the observed case where the eSIM was powered but Slot1 remained selected, causing an indefinite-looking readiness wait. Operations retain the existing deployment/network locks, use bounded attempts and native-command timeouts, and publish progress. A failed Internet test leaves the requested profile and Slot2 selected and reports that connectivity is unverified.

## Adding a profile

**Add eSIM** accepts the carrier address or full LPA code. **Use this eSIM after download** defaults on, producing a **Download and use eSIM** action. QManager identifies the newly installed profile by comparing fresh profile lists; it never chooses an arbitrary profile if the result is ambiguous. The checkbox can be cleared for download only. Preparing eSIM can interrupt the router's existing cellular connection; use the workstation USB proxy when the router will have no Internet connection for the download.

Profile actions use cards with visible buttons on mobile. Connection details, APN/roaming, guided setup and advanced controls remain available as expandable sections. Completion immediately refreshes the parent SIM selection status.

## Reporting and retained settings

The eSIM status snapshot now discovers IPv4 and IPv6 interfaces from cellular default routes instead of assuming `rmnet_data0`. The connected box uses `rmnet_data1`. Only global IPv6 addresses are displayed; link-local addresses are excluded. Provider display also recognizes the agent's `spn` field.

Saved APN, roaming and mobile-data choices are retained. No automatic NV unlock or reboot is added; first-time hardware unlock remains an explicit advanced/guided action. No TTL, HL or zapret rules are changed.

## Verification

Automated checks cover 29 eSIM bridge scenarios, including idempotence, routing before readiness, manual-mode changes, wrong modem identity, unknown profiles, unready cards, ambiguous downloads, both download routes, unavailable protocol families and failed connectivity. Existing physical-return, UIM, SIM-readback, SIM-selection, NR CA, version, presentation and package checks also run. Browser checks cover confirmation/cancel, one combined request, connection feedback, address normalization, download-only choice and mobile button visibility.

The candidate workflow was exercised on the connected FX4210 with the already-active T-Mobile profile. It completed successfully, verified IPv4 and IPv6 over `rmnet_data1`, and populated the corrected IP snapshot. The final signed `.28-2` package was then installed on the connected box and the installed workflow repeated successfully: profile 2 remained enabled on Slot2, IPv4 and IPv6 both passed, both snapshot address fields were populated, and local QManager health passed. No new carrier profile was downloaded for this release. A subsequent installed-web-UI round trip verified preparation from a powered-off eUICC, T-Mobile eSIM to physical Slot1 and return to T-Mobile eSIM. Both protocol families passed HTTPS on each SIM after attachment settled. Returning from physical currently requires Prepare eSIM / refresh profiles before Use eSIM because the live profile cache is cleared. The final eSIM IPv6 check needed one retry after 8 seconds. New-download orchestration remains isolated-test coverage, without a new live carrier download.

Install through **System Settings > Software Update > Update CustomGUI**. The cumulative signed update accepts earlier supported releases through `.27-1`.
