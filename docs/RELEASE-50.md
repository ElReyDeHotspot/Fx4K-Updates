# Notice-directory compatibility revision 50-5

The application runtime is byte-for-byte identical to the tested 50-3 runtime described below. This revision fixes extraction of all approved customer and upstream/GNU notices on the router using USTAR package layers and explicit directory entries. Revised archival packages 49-4 and 48-3 receive the same notice bundle. The installed-version receipt advances to the revised package version; application code, GNU stat and settings are preserved.

See [licensing and GNU source materials](LICENSING.md) and [verification](../verification/release-50-5.json).

# Notice revision 50-4

The application runtime is byte-for-byte identical to the tested 50-3 runtime described below. This package revision adds the approved customer notice, full upstream/GNU license copies and source-location materials. Revised archival packages 49-3 and 48-2 receive the same notice bundle. The installed-version receipt advances to the revised package version; application code, GNU stat and settings are preserved.

See [licensing and GNU source materials](LICENSING.md) and [verification](../verification/release-50-4.json).

# QManager 50-3

This update replaces accumulated web files with one complete current interface. Existing pages, router settings and installed Tailscale connections are retained.

- Removes obsolete JavaScript, styles and page assets from previous builds.
- Makes Tailscale a true optional download with Install, Update and Uninstall controls. Existing installations and sign-in state are preserved.
- Fixes Windows-exported navigation filenames so pages load the current prefetch files.
- Fixes the Speedify status response on the router's JSON utility.
- Keeps login's language picker on bundled languages until signed in.
- Includes the shared ownership utility needed by login and native services.
- Removes consumed installation archives after a successful update.

## Connected-box validation

All 65 exported routes and 816 current files passed authenticated HTTP checks. All 65 routes passed real Chromium rendering and navigation-asset checks with no unexpected console, HTTP or page errors. This includes supported pages, unavailable-feature notices and login/redirect pages; it does not claim that unavailable features work.

All 1,109 managed runtime files matched the new build, nine existing configuration files remained unchanged, QManager's web/native services stayed healthy and firmware verification remained successful. No router reboot was performed.

The QManager folder fell from 88.8 MiB to 47.3 MiB; the web folder fell from 53.3 MiB to 11.7 MiB. These are reported file sizes before flash compression. The data partition had about 627.6 MiB free after temporary install files were removed.

The update and rollback checks passed 49 targeted tests, the Speedify status checks passed 27 tests with the router-compatible jq 1.6, and export normalization passed seven tests.

See [validation results](../verification/release-50-3.json). Development projects are maintained privately; this public repository distributes signed updates, optional packages, client documentation and required third-party material.
