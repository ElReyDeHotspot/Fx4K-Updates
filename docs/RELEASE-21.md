# QManager 0.1.35+inseego.21-1

Cellular → SIM selection now includes **eSIM management** for the slot 2 eUICC:

- Read the EID, installed profiles and profile states with Refresh profiles.
- Unlock eSIM access once, with a separate instruction to reboot when needed.
- Power on the eUICC after boot, with readiness polling.
- Download a profile using its LPA activation code and the router's Internet connection.
- Enable a reported profile, including returning to the factory profile when it appears in the list. No factory profile ID is assumed.

Changes require confirmation. Enable checks the profile against a fresh card read. Long operations run in a procd worker and serialize with SIM/network changes and CustomGUI deployments. Failed operations display a failure instead of reporting success. Downloads do not automatically enable profiles. There is no profile-delete operation.

The update includes the owner-supplied AArch64 `modem-agent` at `/data/qmanager-inseego/bin/modem-agent` with executable permissions. This is independent of the Windows utility's `/data/socketlogic/modem-agent`. It runs only when an eSIM action is requested; the onboarding daemon is never started. Binary provenance and checksum are in `runtime/modem-agent.json`.

Use a LAN connection for profile changes. Newly unlocking requires one reboot; eUICC power must be enabled again after each reboot. Use the existing SIM controls above the card to select slot 2. Configure the carrier's APN and roaming in the stock modem settings when required. The QManager download path uses the router's WAN; the Windows ADB proxy is not assumed. No eSIM activation, profile switch or modem unlock occurs during package installation.

Activation codes are accepted only by the authenticated, same-origin POST endpoint. The private pending request is mode 0600, removed as the worker starts, and never copied into status, logs or the signed feed. Responses and status files do not include the submitted activation code. A code can briefly appear in the local root-only agent process arguments while the download runs, because that is the supplied agent's interface.

The existing feed compatibility remains **FX4210 2.27.1 SVN 7**. A unit sold as FX4200 must report that exact supported identity to use these controls. Enrollment and predecessor verification remain required.

## Rebuild

Start with the complete `.19` frontend, apply `gui/integration.patch` and copy the `.20` components as documented in RELEASE-20. Then apply `gui/esim-integration.patch`, copy `gui/inseego-esim.tsx` to `components/inseego-esim.tsx`, and set package.json version to `0.1.35-inseego.21`. Build with the existing locked dependencies.

Build the cumulative runtime on the checksum-verified `.20` archive, overlaying `runtime/` and the new static export with `--fork 0.1.35-inseego.21`. Build the delta against `.19-1`, accepting the exact `.20-2` and `.20-3` runtime hash `bf9d9b01e31fcebd6862dc468cb0a6fba543fbf30716bbc12f1375e7e9993113`. Sign using the existing feed key outside the repository. Published artifacts are immutable.

## Verification

`tests/test_esim.py` exercises authentication, same-origin checks, explicit confirmation, unsupported hardware, invalid activation codes/profile IDs, private-code cleanup, duplicate requests, network locking, current-profile validation, successful commands and agent failure handling using a fake modem. Set `ESIM_CGI_BASE` to the checksum-verified runtime's `lib/cgi_base.sh`. The native agent hash and AArch64 ELF identity are checked as well.

The frontend production build and TypeScript checks pass. Existing NR, version-guard and feed-package tests remain required. Real eSIM download, unlock and profile activation require an operator-selected activation code/profile and are not performed during release verification.
