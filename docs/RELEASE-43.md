# SSH terminal sizing, package feeds and speedtest — 0.1.35+inseego.43-1

The SSH terminal previously fitted itself to a padded border-box container. Its screen could exceed the usable height and clip the bottom row. A separate unpadded inner container now provides the fit dimensions, including after desktop/mobile resizing. Existing scrollback remains available, and **Scroll to bottom** returns to the latest prompt without clearing output.

The top **Disconnect Wi-Fi WAN** button now submits the disconnect directly, matching Scan Wi-Fi and Test Internet. Connecting to a network retains its existing confirmation. Backend authentication, origin checks and shared-operation locks remain enforced.

## One-time distro-feed repair

On supported FX4210 firmware 2.27.1 SVN 7 with OpenWrt 23.05.4 and aarch64_cortex-a53 architecture, a background maintenance worker repairs only the known generated feed entries. Matching base/packages/routing entries move from downloads.openwrt.org to the official archive endpoint. The matching unavailable sdx75 target and nvtl/qti vendor entries are commented out. Other hosts, versions, architectures, custom feed files and user edits are retained. Original contents are backed up when a change is required; a persistent completion marker prevents later manual choices from being overwritten.

The download host returned HTTP 503 during device testing. The matching archive feeds downloaded successfully and passed signature verification with the router's existing trusted keys. No packages are installed or upgraded by this worker, and signature enforcement stays enabled. These are matching user-space repositories, not a replacement source for Inseego-specific packages or custom-kernel modules. Individual package dependencies still require review. LuCI is not added or installed.

## Shell speed test

The update adds `/usr/bin/speedtest` as a shortcut to the already-installed `/usr/bin/ndt7-client`. Existing unrelated commands at that path are preserved. Run:

```sh
speedtest
```

Optional native arguments are supported, for example `speedtest -format json` or `speedtest -quiet`. This tests the router's active Internet route. It can use Wi-Fi WAN or a VPN; it is not automatically bound to cellular. Earlier no-SIM tests used Wi-Fi WAN. During post-installation testing, cellular service was active and the latest M-Lab client IPv6 address matched an address assigned to rmnet_data1, confirming that run used cellular IPv6. IPv4 and IPv6 can select different WAN paths.

## Verification

Five maintenance tests cover targeted feed rewriting, preservation of unknown entries, backup and one-time behavior, symlink rejection and shortcut collision handling. Browser tests with the production export cover 240-line terminal scrollback, wheel scrolling, bottom-row fit, Scroll to bottom, mobile/desktop resizing, direct disconnect submission and existing connection/password behavior. Signed-package checks cover hashes, embedded helper source, predecessors and preserved configuration boundaries.

The signature-verified 43-1 package was installed on the connected FX4210. All 1,106 changed files matched the signed package after testing. A real browser SSH session passed the 240-line scrolling, wheel, bottom-button and desktop/mobile clipping checks. The real top Wi-Fi disconnect button completed without a second confirmation; a temporary shared-operation lock required retrying the request. The saved Wi-Fi network was used temporarily for verification and returned to its original OFF preference. The post-installation maintenance marker, signed refresh of all three distro feeds and native speedtest shortcut passed. Existing configuration files and both mangle tables were unchanged, the boot ID did not change, and persistent Inseego OTA protection remained OFF. See [verification](../verification/release-43.json).
