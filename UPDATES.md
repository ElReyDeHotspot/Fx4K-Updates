# Updates log

[Board spec sheet and onboarding](README.md) · [Update and recovery guide](docs/UPDATING.md)

The three latest signed QManager updates. [View the package feed](feed/Packages) for the published version.

## Current update: 0.1.35+inseego.50-5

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

## Previous update: 0.1.35+inseego.49-4

- Adds the approved customer and full third-party notices; application runtime bytes are unchanged.


- Makes **Enable eSIM — NV 67312** visible in SIM Selection → Setup eSIM.
- Labels the existing verify/unlock action with its NV item and explains readback and reboot requirements.
- Retains confirmation before unlocking; opening the page does not change the modem.

## Previous update: 0.1.35+inseego.48-3

- Adds the approved customer and full third-party notices; application runtime bytes are unchanged.


- Hides Cell Scanner from the menu while reliable 5G neighbor results are unvalidated.
- Keeps old scanner bookmarks readable with a clear notice and a link to Cellular Information.
- Stops those pages from polling neighbor readings or starting carrier scans.

See [scanner findings and validation](docs/RELEASE-48.md).

[License notices and GNU source materials](docs/LICENSING.md).
