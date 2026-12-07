# QManager 0.1.35+inseego.22-1

The remaining FX4200-eSIM-APP functions are available under **Cellular → SIM selection → eSIM management**. The update retains the bundled AArch64 modem-agent, profile list, EID, download and activation controls from `.21`.

## APN and roaming

Choose Automatic APN, Simbase (`simbase.us`) or Custom APN. Roaming and mobile data have separate switches. Custom and Simbase replace native profile 1 with IPv4/IPv6 and empty APN credentials, matching the Windows app; automatic APN retains the saved profile. The worker verifies the APN mode and custom APN by reading the native API back before reporting success. Roaming and mobile-data API requests must succeed as well.

The optional Simbase RoamGuard preset is a separate, explicit opt-in. It matches the Windows app's eight-value preset, enables international roaming, and replaces the remaining guard settings. It is available only with Simbase and roaming enabled. The worker checks the resulting international-roaming flag. Other modes retain RoamGuard settings.

The worker also applies the Windows app's WAN default-route setting and requests the native network rescan. APN operations serialize with other SIM/network changes. If a command or read-back fails, the UI reports failure and warns that some changes may have been applied; it does not claim rollback. The guide stays at the failed step. Draft form values are labeled as drafts; the last successful application is shown separately.

## Workstation USB proxy

In Download route choose **Workstation USB proxy**, download the kit, extract it, and run `Start-eSIM-Proxy.cmd` on a Windows PC with Internet, Python 3 and Android platform-tools. Keep the router connected through authorized USB ADB. The helper selects the only connected device or accepts an explicit serial argument, starts a loopback proxy at `127.0.0.1:8888`, and sets `adb reverse tcp:8888 tcp:8888` on that device. It does not stop or restart the ADB server.

Use **Check proxy** to verify that this route can reach an Internet HTTPS endpoint, then download the profile while leaving the helper open. The check does not guarantee a specific carrier's SM-DP+ service or activation code will work. QManager sets the agent's proxy environment only for that download; Router Internet clears inherited proxy variables. Arbitrary proxy URLs and proxy credentials are not accepted.

The helper uses Python's standard library. It binds only to the PC's loopback address, accepts CONNECT to port 443, and tunnels TLS bytes without decrypting them or logging destinations, activation codes or payloads. The browser cannot start a Windows program or create ADB forwarding itself; this step remains on the workstation. Linux/macOS manual commands are in the kit's README. Press Ctrl-C to stop; the README also gives the command to remove forwarding.

## Guided full setup

Start the guide to follow the sequence: verify/unlock → reboot only if newly unlocked → power eUICC and wait for readiness → download or choose an installed profile → enable the chosen profile → apply APN/roaming → select SIM 2 using the existing SIM controls → verify and finish.

Each modem write has its own confirmation. The unlock command performs the same read-back as the Windows app and may write the access setting if it is not already unlocked. A newly unlocked modem must actually reboot before the guide advances to power: the guide compares the kernel boot ID, rather than trusting a browser button. The separate reboot button is confirmed. Progress is stored privately in `state/esim-guide.json` and survives reboots; activation codes and proxy credentials are never part of it. Reconnect and sign in after reboot, then return to SIM selection to resume. Closing the guide retains completed modem changes.

Out-of-order guide actions are rejected. Failures do not advance it. The finish step reads the native active-slot status and refuses completion while SIM 2 is not active. Completion confirms the setup sequence and active slot, not carrier attachment or Internet connectivity. **Refresh modem status** shows the slot, native identity, service, signal and rmnet_data0 IP addresses so the operator can check the resulting connection.

## Compatibility and release

Supports the same enrolled **FX4210 2.27.1 SVN 7** identity as the existing feed, including qualifying hardware sold as FX4200. Cumulative upgrade predecessors are `.19-1`, `.20-2`, `.20-3`, and `.21-1`, each with its exact runtime hash. Package installation does not run a setup, reboot, unlock, proxy, APN change or activation.

The code and package are verified with fake-modem tests and a local browser fixture. No ADB device was connected for `.22` hardware validation. Real APN/roaming writes, modem reboot, USB forwarding, eUICC power and a carrier profile download/activation have not been verified in this release. See `verification/release-22.json` for the checks actually performed.

## Build

Use the `.21` full frontend integration, replace `components/inseego-esim.tsx` with `gui/inseego-esim.tsx`, and set package.json version to `0.1.35-inseego.22`. Run the project's locked production build. Run `python3 build_workstation.py` to regenerate the reproducible kit at `runtime/www/tools/esim-workstation-proxy.zip`.

Overlay `runtime/` and the static export on the checksum-verified `.21` runtime using `build_runtime.py --fork 0.1.35-inseego.22`. Build a cumulative `.19` delta with `build_feed.py`, revision 1, plus the exact `.20-2` / `.20-3` hash `bf9d9b01e31fcebd6862dc468cb0a6fba543fbf30716bbc12f1375e7e9993113` and `.21-1` hash `e7ab7189af174811d5154c3eb11549db9249b4350e26d5dfc737c2136c20fd8a`. Sign with the existing feed key kept outside the repository. Published artifacts remain immutable.
