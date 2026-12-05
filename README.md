# Fx4K Updates

Signed OpenWrt package feed for enrolled deployments on the Inseego FX4210 with modem firmware 2.27.1 SVN 7.

## Current update: 0.1.35+inseego.45-3

- Repairs updates on older clients with missing `stat`, and safely updates when QManager is already stopped.
- Adds **Manual DNS** with carrier, popular IPv4/IPv6 presets and custom addresses.
- Adds optional **WARP / WARP+** setup and profile import.
- Adds full **WireGuard client and server** controls, generated client configurations, private exports, boot settings and live handshakes/byte counters.
- Tested DNS changes, client/server tunnels, LAN forwarding and Internet sharing on the connected FX4210 in both address families. Live WARP+ entitlement still requires the customer's license and a successful tunnel check.

See [client update recovery](docs/RELEASE-45-3.md) and [DNS/VPN setup](docs/RELEASE-45.md).

## Previous update: 0.1.35+inseego.44-1

- Fixes ZeroTier remaining stopped after reboot while **Start on boot** stays ON.
- Retries startup through busy network/update locks and keeps the saved preference separate from startup failure status.
- Makes boot-preference saves durable before acknowledging success.
- Verified automatic startup and unchanged node identity across a requested router reboot.

See [client instructions and verification](docs/RELEASE-44.md).

## Previous update: 0.1.35+inseego.43-1

- Fixes clipped SSH terminal output and adds **Scroll to bottom**.
- Makes the top **Disconnect Wi-Fi WAN** button act immediately.
- Repairs matching distro feeds once, preserving custom repositories and signature enforcement.
- Adds the **speedtest** shell shortcut for the installed M-Lab client; it tests the active WAN route.

See [scope and validation](docs/RELEASE-43.md). Installed and tested on the connected FX4210.

## Previous update: 0.1.35+inseego.42-1

- Adds opt-in **Automatic QManager updates**, using the signed feed on a daily, three-day or weekly schedule.
- Clearly separates **QManager Software Updates** from **Inseego Router Firmware Updates (OTA)**. Inseego OTA stays OFF by default.
- Adds **Live Traffic** with raw byte totals, per-device/application observations, DNS identification, recent flows and CSV export.
- Adds website/domain and device Internet block lists, with independent enable/disable controls.

See [setup, monitoring scope, blocking limitations and validation](docs/RELEASE-42.md).

## Previous update: 0.1.35+inseego.41-1

- Fixes blank Speedify JSON responses on fresh devices with no cached WAN state.
- Restores Install after an interrupted download, while keeping it disabled during a real installer operation.
- Adds a clear **Retry status** action for unavailable or incomplete responses.

See [Speedify installation-state fix and validation](docs/RELEASE-41.md).

## Previous update: 0.1.35+inseego.40-2

- Adds **Forgot password?** instructions for resetting only the QManager login password through USB ADB.
- Includes a manual, root-only QManager reset helper; router settings are retained.
- Retains the one-time firmware OTA default OFF and optional Speedify installation.

See [password recovery instructions and validation](docs/RELEASE-40.md).

## Previous update: 0.1.35+inseego.39-1

- Sets firmware OTA to **OFF** automatically once after this update, including devices that previously had OTA enabled.
- Uses the reversible saved-URL protection and disables automatic polling. Clients may turn OTA ON afterward; that choice remains saved.
- Leaves QManager’s signed updates available and preserves the optional Speedify installation flow.

See [OTA default behavior and verification](docs/RELEASE-39.md).

## Previous update: 0.1.35+inseego.38-6

- Adds **Local Network > WAN Bonding** with optional Speedify installation, Router License activation, connection controls, mode and WAN priorities.
- Embeds Speedify’s official graphical dashboard, with equal-width cards and aligned controls across desktop and mobile.
- Keeps Speedify in a private network namespace; uses owned forwarding/NAT and LAN IPv4 policy rules while preserving native WAN routing and mangle rules.
- Fixes recorder hooks so they return to the native startup/shutdown dispatcher; restores normal later-service startup and OTA protection.
- Downloads the pinned vendor client and official GUI directly instead of bundling proprietary binaries or replacing the router's web server.

See [Speedify setup, scope and validation](docs/RELEASE-38.md). Activation requires a Speedify Router License; IPv6 remains native.

## Previous update: 0.1.35+inseego.37-3

- Adds continuous Smart SQM with independent upload/download control, configurable rate floors and active cellular interface following.
- Adds an independent persistent reboot recorder and downloadable reports under System.
- Adds a Home Screen battery card showing installation status and charge percentage, with explicit unavailable/stale handling.

See [controls, validation and limitations](docs/RELEASE-37.md). A/A+ is a target and requires client-side verification.

## Previous update: 0.1.35+inseego.36-1

- Adds **Smart Tune** to SQM: capacity measurement, automatic rate trials and repeated grade verification.
- Targets A+ and favors faster profiles within the best repeated grade; saves a verified profile or restores the previous settings.
- Provides progress, cancellation, persistent results and manual override. Calibration runs only on demand.

See [Smart Tune behavior and verification](docs/RELEASE-36.md). Cellular conditions and IPA forwarding paths still require client-side validation.

## Previous update: 0.1.35+inseego.35-4

- Adds **Local Network > SQM** with HTB + FQ-CoDel, explicit WAN selection, rate limits, startup preference and queue counters.
- Adds a confirmed **Test bufferbloat** action with idle/loaded latency, throughput, indicative grade and before/after results.
- Preserves native modem queues and existing TTL/HL, Traffic Engine and IPA settings; remains off until explicitly applied.
- Includes a detailed [FX4200 hardware specification sheet and diagrams](docs/FX4200-SPECIFICATIONS.md).

See [SQM controls, pre/post measurements and limitations](docs/RELEASE-35.md). The connected cellular test improved from indicative C to A at conservative 10/2 Mbit/s limits; this is not a client-side Waveform certification.

## Previous update: 0.1.35+inseego.34-2

- Adds **SSH Terminal** immediately beneath **AT Terminal**.
- Provides an interactive root SSH terminal with resizing, Ctrl+C and disconnect controls.
- Uses the existing router SSH password, verified native host keys and QManager session authentication.
- Includes the ARM64 gateway, offline terminal renderer, sources and license notices.

See [SSH Terminal and validation](docs/RELEASE-34.md). Install through **System Settings > Software Update > Update CustomGUI**.

## Previous update: 0.1.35+inseego.33-3

- Adds **Monitoring > ZeroTier** directly beneath Tailscale.
- Provides an optional **Install and start ZeroTier** button, start/stop, startup preference, network join/leave, permissions and peer status.
- Bundles a verified ARM64 ZeroTier 1.16.2 client, its build script, upstream source and license notices.
- Starts new network memberships with default routes, public routes and DNS disabled.

See [ZeroTier controls and validation](docs/RELEASE-33.md). Updating QManager makes the install option available; it does not activate ZeroTier automatically.

## Previous update: 0.1.35+inseego.32-1

- Keeps secondary NR bands, PCI and configured bandwidth visible while fresh polls confirm the same SIM and serving context.
- Clears retained configuration after cell/SIM/frequency changes, disconnects, query failures or polling gaps.
- Shows the original report age and identifies retained values as configured channel bandwidth.

See [CA cache handling and device validation](docs/RELEASE-32.md). Install through **System Settings > Software Update > Update CustomGUI**.

## Previous update: 0.1.35+inseego.31-3

- Adds **System Settings > Firmware OTA**, with ON/OFF and verified configuration status.
- OFF redirects the default and carrier-specific firmware URLs to a closed local endpoint and disables automatic polling.
- ON restores the exact original addresses and saved polling setting.
- Retains native updater services and watchdog settings. Signed QManager updates remain available.

See [firmware OTA control and connected-device validation](docs/RELEASE-31.md). Install through **System Settings > Software Update > Update CustomGUI**.

## Previous update: 0.1.35+inseego.30-2

- Fixes the Wi-Fi eSIM download proxy losing its upstream DNS during SIM changes.
- Isolates the resolver directory so firmware atomic file replacement cannot redirect Wi-Fi DNS queries to a cellular DNS server.
- Activates an updated proxy helper automatically during installation, while retaining the saved Wi-Fi connection.

See [resolver fix and connected-device validation](docs/RELEASE-30.md). Install through **System Settings > Software Update > Update CustomGUI**.

## Previous update: 0.1.35+inseego.29-2

- Adds **Local Network > Wi-Fi WAN**: scan, join a 5 GHz WPA2 upstream network, verify Internet and restore previous WAN priorities on disconnect.
- Adds **Wi-Fi WAN** to the eSIM download routes, with an isolated resolver and a loopback HTTPS tunnel bound to Wi-Fi.
- Keeps the router's access points running; the 5 GHz AP follows the upstream channel. IPv4 prefers Wi-Fi; the existing IPv6 WAN policy is retained.
- Saves the derived WPA2 key privately for reconnecting after startup. API responses contain no password or key.

**Limitation in .29, fixed in .30:** Wi-Fi remains associated during physical/eSIM switching, but Internet continuity is not yet reliable: 19 of 43 HTTPS probes failed in the full switching test. See the [test evidence](verification/release-29-sim-roundtrip.json).

See [Wi-Fi WAN setup and validation](docs/RELEASE-29.md). Install through **System Settings > Software Update > Update CustomGUI**.

## Previous update: 0.1.35+inseego.28-2

- **Use eSIM** now prepares the eUICC, selects Slot2, enables the chosen profile if needed and verifies cellular Internet in one confirmed action.
- **Download and use eSIM** handles a newly installed profile automatically, with a download-only option.
- Uses visible mobile profile cards, immediate SIM-status refresh and separate IPv4/IPv6 test results.
- Fixes IP reporting for the actual cellular interface, including `rmnet_data1`.

See [streamlined eSIM workflow and validation](docs/RELEASE-28.md). Install through **System Settings > Software Update > Update CustomGUI**.

## Previous update: 0.1.35+inseego.27-1

- Fixes the bundled modem-agent parser to allow a blank MatchingID for EID-based carrier downloads.
- Accepts the SM-DP+ hostname, short QR format or complete LPA code, preserving an empty ID exactly.
- Includes a reproducible hash-guarded binary patch and ARM emulation regression checks. Live T-Mobile download verified on the connected FX4210; the downloaded profile remains disabled.

See [address-only activation release notes and validation](docs/RELEASE-27.md). Install through **System Settings > Software Update > Update CustomGUI**.

## Previous update: 0.1.35+inseego.26-1

- Removes the Simbase APN and roaming-guard presets; Automatic and Custom remain.
- Explains the bundled modem-agent limitation for address-only activation codes.

See [release notes and validation](docs/RELEASE-26.md). Install through **System Settings â†’ Software Update â†’ Update CustomGUI**.

## Previous update: 0.1.35+inseego.25-1

- Replaces **Power off eSIM** with **Return to Physical â†’ Slot 1 | Slot 2**.
- Verifies physical mapping and SIM readiness, with timeout and previous-route restoration.
- Reconciles stale SIM-manager switching state using coherent native modem readback.
- Keeps recovery available while the old switching flag is stuck; neither physical slot is locked.

See [physical SIM recovery notes and validation](docs/RELEASE-25.md). Install through **System Settings â†’ Software Update â†’ Update CustomGUI**.

## Previous update: 0.1.35+inseego.24-1

- Replaces eSIM JSON and command dumps with labeled EID, eUICC readiness, profile ICCIDs, active SIM identity, network and signal fields.
- Separates physical-SIM identity from eSIM profile identity and marks old snapshots.
- Adds clear operation progress, completion and failure messages. Raw data stays under Advanced diagnostics.

See [readable eSIM release notes](docs/RELEASE-24.md). Install through **System Settings â†’ Software Update â†’ Update CustomGUI**.

## Previous update: 0.1.35+inseego.23-2

- Simplifies SIM Selection to **Select Slot1**, **Select Slot2**, **Setup eSIM**, and **Power off eSIM**. Both physical slots remain available.
- Fixes selection of detected, uninitialized SIMs.
- Adds fresh NR secondary band, PCI and configured channel bandwidth when the modem reports BWP configuration. Secondary signal stays unknown.
- Corrects NR CA status, partial bandwidth totals and duplicate carrier rows.

See [release notes and validation](docs/RELEASE-23.md). Install through **System Settings â†’ Software Update â†’ Update CustomGUI**.

## Previous update: 0.1.35+inseego.22-1

- Adds **APN/roaming/mobile-data controls**, including automatic, Simbase, custom APN and the optional Simbase RoamGuard preset.
- Adds **Workstation USB proxy** downloads with a downloadable Windows/Python helper and a proxy check.
- Adds **Guided full setup**, saved progress across reboot, and native modem/SIM status.

See [full eSIM setup release notes](docs/RELEASE-22.md). This cumulative update accepts `.19-1`, `.20-2`, `.20-3` and `.21-1`. Live hardware verification is pending; automated and simulated UI checks are recorded in `verification/release-22.json`.

## Previous update: 0.1.35+inseego.21-1

- Adds **eSIM management** under **Cellular â†’ SIM selection**: EID/profiles, one-time unlock, eUICC power, LPA download and profile enabling.
- Includes the executable owner-supplied `modem-agent`; no manual ADB push is needed for QManager.
- Uses authenticated, confirmed background operations and the existing signed-update/rollback mechanism. Installation does not unlock, activate or switch an eSIM.

This cumulative update accepts the enrolled `.19-1`, `.20-2` and `.20-3` releases. See [eSIM release notes](docs/RELEASE-21.md) for setup and build instructions.

## Previous update: 0.1.35+inseego.20-3

- Adds NR primary and secondary **serving frequencies** to the CA information, separate from neighbor frequencies. The carrier list refreshes during speedtests. Missing secondary band, PCI, bandwidth and signal values remain unknown.
- Adds **CustomGUI updates** with **Check for updates** and **Update CustomGUI** under **System Settings â†’ Software Update**.
- Uses the existing signed package feed, authenticated same-origin requests, background installation, predecessor verification and rollback.

This cumulative release upgrades either the enrolled **0.1.35+inseego.19-1** baseline (runtime hash `7782b06acaf2c7e3ee98f1e2d0090b5da96198ba26e110f2f3df47351f28ab7b`) or **0.1.35+inseego.20-2** (runtime hash `bf9d9b01e31fcebd6862dc468cb0a6fba543fbf30716bbc12f1375e7e9993113`).

**Stale box or missing the button?** Follow the [step-by-step update, enrollment and recovery guide](docs/UPDATING.md), including its checksum-verified updater refresh. Then already enrolled `.19-1` boxes can install this release and its new button with:

```sh
/data/.fx4k-updates/fx4k-update
```

After verified completion, reload CustomGUI and use the buttons for later updates. See [release notes and verification](docs/RELEASE-20.md).

## Enroll an existing installation

Paste this line into an existing root SSH session on the FX4210. Enrollment requires CustomGUI 0.1.35-inseego.19 to be installed and initialized, plus network access to GitHub.

```sh
( umask 077; f=$(mktemp /tmp/fx4k-enroll.XXXXXX) || exit 1; trap 'rm -f "$f"' EXIT; curl -q -fsS --proto '=https' 'https://raw.githubusercontent.com/ElReyDeHotspot/Fx4K-Updates/189dda1eaf605236c20a8d08230aa988aa040f3a/setup/enroll-fx4k.sh' -o "$f" && printf '%s  %s\n' '80a657e75f4bf13d7e45bdb9eba6e09557ea5c65374038d9aad3a9ad95c3ff7e' "$f" | sha256sum -c - && sh "$f" )
```

The command verifies the checksum of the pinned [enrollment script](setup/enroll-fx4k.sh). The script checks the installed CustomGUI files and the feed signature before recording enrollment. No GitHub token is required.

Run `/data/.fx4k-updates/fx4k-update` from the routerâ€™s root shell to apply a signed update, or add `--check` to check the published version.

## Feed packages

The initial package records compatibility with CustomGUI 0.1.35-inseego.19. Future packages can contain only the changed runtime files for an exact predecessor release. The update worker verifies that predecessor before applying an upgrade and checks the web service and poller after applying it.

Feed artifacts are in `feed/`. The build tool signs `Packages` with OpenWrt usign and verifies the result against the supplied public key. Keep the signing key outside the repository and increment the package version for every publication. The full CustomGUI bundle and installer are distributed separately.

## Sources and building

`runtime/` contains the changed native provider, read-only NAS helper and authenticated update bridge. `gui/` contains the two new UI components and a patch against CustomGUI `.19` source. Apply `gui/integration.patch`, copy the component files to the paths noted in [release notes](docs/RELEASE-20.md), then build the static frontend with the full CustomGUI source and its locked dependencies.

`build_runtime.py` overlays those files and the static web export on a checksum-verified full baseline. It retains old static assets so this delta does not remove runtime files. Pass the resulting runtime and manifest to `build_feed.py` with `--previous-runtime`, `--previous-manifest`, and the signing key kept outside the repository. The full runtime archive is a build intermediate, not the published update; publish the signed IPK, package index and public key in `feed/`.
