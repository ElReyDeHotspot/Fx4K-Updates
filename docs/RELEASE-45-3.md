# Client update recovery — 0.1.35+inseego.45-3

This revision fixes two startup conditions seen when updating an older client installation:

1. The full-install directory contains the `coreutils-stat` package, but the package was never installed. Sourcing `native.sh` fails with `stat: not found`, including when the updater calls the old service's Stop action.
2. After `stat` is repaired, the old Stop action asks ubus to delete an unregistered QManager service. ubus returns `Command failed: Not found`, aborting the update before runtime replacement.

## Recover the enrolled client

From the router's root shell, run:

```sh
/data/.fx4k-updates/fx4k-update
```

The signed feed supplies 45-3. It supports the older enrolled versions and an unpacked 45-2 receipt. The existing enrollment key and client remain valid. Authentication, SIM/APN, DNS/VPN preferences and other saved settings are preserved.

## Changes

Before stopping QManager, the updater checks whether `stat` can verify the runtime directory's root ownership. If it cannot, the updater verifies the existing bundled `coreutils-stat_9.3-1_aarch64_cortex-a53.ipk` against its pinned SHA-256, extracts only its executable, verifies that executable's SHA-256, and installs it privately as `/data/qmanager-inseego/bin/stat`. The app-private tool is retained during rollback so the predecessor can restart. A working system `stat` needs no repair. The update does not recursively invoke opkg while its global lock is held, alter system stat links, or remove ownership checks.

The updater also inspects the registered service before invoking the predecessor's Stop action. An absent service is already stopped and is safe to update. Real ubus failures still abort. The updated service's own Stop action also succeeds when the service is absent.

Manual DNS, WARP/WARP+ and WireGuard functionality from [45-2](RELEASE-45.md) is retained. No WARP account registration or WARP+ verification is required by this repair.

## Validation

- Isolated transaction tests cover missing stat with an absent or registered service, successful recovery, checksum rejection before service changes, rollback with a usable stat prerequisite, existing system-stat compatibility, foreign symlink refusal, root ownership and bus failures.
- The actual ARM64 prerequisite bootstrap ran on the connected FX4210 with a restricted PATH containing no stat and with `LD_LIBRARY_PATH` unset. UID, GID, permissions, size, modification time, device and inode readings matched the system utility.
- Existing DNS/VPN and ZeroTier regression tests passed.
- The signed package is tested with QManager deliberately stopped before installation, reproducing the client's absent-service condition.

Prerequisite package SHA-256: `d092e248cede33290fa7cc18d1137a83ab56d6b8f249f573ab8f6b0a43f9c9ae`. Executable SHA-256: `06d53f3a1470a66560f89775dbb01d3ad8204bc6aa320001777f319b07557205`. Provenance is recorded in `runtime/stat.json`; the GNU utility is extracted from the existing bundled GPL-3.0-or-later dependency.

The installed 45-3 package passed verification of all 1,152 changed files and the loopback web health check. The router did not reboot. Existing configuration hashes and IPv4/IPv6 mangle rules matched their pre-update values, and Inseego OTA remained OFF.
