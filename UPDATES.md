# Updates log

[Board spec sheet and onboarding](README.md) · [Update and recovery guide](docs/UPDATING.md)

The three latest signed QManager updates. [View the package feed](feed/Packages) for the published version.

## Current update: 0.1.35+inseego.51-2

- Moves Device Uptime above Network Mode and fits Speedtest below it.
- Aligns Device metrics to the right of Carrier Aggregation on desktop.
- Preserves the installed charge limit and all 54 existing upgrade paths.

See [dashboard layout and validation](docs/RELEASE-51-2.md).

## Previous update: 0.1.35+inseego.51-1

- Adds battery charge limits and moves battery controls into Device Information.
- Groups Network Mode, device uptime, and Inseego Speedtest in Network Status.
- Adds WAN monitoring settings and diagnostics to Reboot Recorder.
- Completed eight native Speedtests and a 15-minute reboot watch at a 50% charge limit.

See [dashboard changes and validation](docs/RELEASE-51.md).

## Previous update: 0.1.35+inseego.50-5

- Fixes license-directory extraction on the router using USTAR packages and explicit folder entries.
- All 37 installed notice files were hash-verified on the connected FX4210.
- Provides GNU stat source/build materials and a signed catalog for all three public packages.
- This is a notice-only package revision; application runtime bytes match 50-3.

- Adds the approved Chester Tech customer notice and full third-party license texts to every public IPK.

- Cleans obsolete interface files while retaining all current pages and settings.
- Adds true optional Tailscale downloads with Install, Update and Uninstall; existing installations remain intact.
- Fixes page prefetch filenames, Speedify status parsing and the pre-login language lookup.
- Removes completed update staging archives.
- Verified 65 routes and 816 current files on the connected FX4210 without a router reboot.

See [cleanup and validation results](docs/RELEASE-50.md).

[License notices and GNU source materials](docs/LICENSING.md).
