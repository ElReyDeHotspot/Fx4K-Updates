# Update an existing CustomGUI box

This feed supports the Inseego FX4210 running modem firmware **2.27.1 SVN 7**. For first-time enrollment, start with the [README onboarding steps](../README.md#onboard-and-enroll-a-box). Published features and versions are listed in the [updates log](../UPDATES.md).

## 1. Connect to the right box

Connect to its LAN/Wi-Fi and open its current address. The usual address is `192.168.1.1`; use the box's actual address if changed. Open PowerShell and connect:

```powershell
ssh root@192.168.1.1
```

Enter that box's root password when prompted. The SSH password and CustomGUI login password can differ.

## 2. Identify the installed release

Run these commands inside the root SSH shell:

```sh
cat /data/qmanager-inseego/state/fx4k-release
test -x /data/.fx4k-updates/fx4k-update && echo 'Updater installed'
/opt/nvtl/bin/read_atcmd ATI
```

An enrolled baseline box reports `0.1.35+inseego.19-1` followed by a SHA-256 hash. A later supported release will have a higher Inseego number. Do not edit the release file: the version and hash identify the predecessor required by the signed package.

## 3. Already enrolled, but missing the update button

An enrolled `.19-1` box needs one SSH update to install the new button. No re-enrollment is necessary. First refresh its updater with this checksum-verified, pinned command. It preserves the original client, checks the enrolled key and firmware, and verifies the signed feed before promoting the replacement. Fresh request identifiers prevent GitHub's raw-file cache from mixing an older package index with a newer signature.

```sh
( umask 077; f=$(mktemp /tmp/fx4k-refresh.XXXXXX) || exit 1; trap 'rm -f "$f"' EXIT; curl -q -fsS --proto '=https' 'https://raw.githubusercontent.com/ElReyDeHotspot/Fx4K-Updates/09e5dc43a0bff290bdad9b4026062d052c234d3e/setup/refresh-updater.sh' -o "$f" && printf '%s  %s\n' '2ed229fc598bf52d9f5456d285ff19a10801a0120991a091e1d90265e8eaa717' "$f" | sha256sum -c - && sh "$f" )
```

Then install the signed package:

```sh
/data/.fx4k-updates/fx4k-update --check
/data/.fx4k-updates/fx4k-update
cat /data/qmanager-inseego/state/fx4k-release
```

The check must print `Feed signature verified`. The install must finish with `CustomGUI ... verified`. The published package at this documentation update is **0.1.35+inseego.47-1**. Its signed installer checks the recorded predecessor; consult the [current release notes](RELEASE-47.md) and [feed](../feed/Packages). If an old client still reports `.19-1`, or a feed signature check fails immediately after publication, run the refresh command above before retrying. Do not manually change the version marker or disable signature verification.

Reload CustomGUI in your browser, sign in, and open **System Settings → Software Update**. If the old interface is cached, use **Ctrl+F5**. You should see **CustomGUI updates**, the installed release, and both update buttons.

## 4. CustomGUI `.19` is installed, but the box is not enrolled

Use the checksum-verified, pinned enrollment command in the [repository README](../README.md#enroll-an-existing-installation), then run step 3. Enrollment checks the exact `.19` baseline files and installs the public signing key. No GitHub account or token is needed on the router.

## 5. A box older than `.19`, modified, or missing CustomGUI

This delta feed cannot identify an arbitrary older or modified runtime safely. First bring it to the supported `.19` baseline using the full **CustomGUI / SMT Offline Tool FX4210 deployment bundle** supplied with your installation:

1. Record the current release and save its configuration using **System Settings → Configuration Backup**, if available.
2. Confirm that the box is an FX4210 with modem firmware **2.27.1 SVN 7**.
3. Use the full installation bundle's deployment instructions to install CustomGUI `.19`. This repository contains update deltas, not the full initial installation bundle.
4. Open CustomGUI and complete its login/setup if required.
5. Run the pinned enrollment command from the README.
6. Follow step 3 to install the current signed release and its update buttons.

If the full bundle is missing, obtain it from the distributor before proceeding. A stock-only box, different model, different modem firmware, or unknown release hash needs the correct full installer; changing the marker does not make it compatible.

The factory **Deploy FX4200.cmd** installer refuses an existing CustomGUI tree. For an older existing installation, obtain the qualified baseline migration/recovery procedure from the distributor; do not use `--finish-existing` to force an unrelated old release, uninstall it blindly, or factory-reset it just to enroll. The original automatic path was qualified for `.19-1` and `.20-2`; later signed packages list additional exact predecessors. Use the current signed package and its matching recorded release.

## 6. Future updates from inside CustomGUI

1. Sign in and open **System Settings → Software Update**.
2. Click **Check for updates**. This verifies the feed signature and shows the published version.
3. When an update is available, click **Update CustomGUI**.
4. Keep the box powered while it installs. The web page may briefly disconnect; the installer continues and the page reconnects automatically.
5. Wait for the verified completion message, then click **Reload CustomGUI**.
6. Confirm that the installed version matches the published version.

Checks and installs are serialized, and the signed package must match the installed predecessor. An up-to-date box leaves the install button disabled. Automatic QManager updates are optional and can be configured under System Settings → Software Update; they are separate from Inseego firmware OTA.

## 7. Verify CA information

Open **Cellular Information → Carrier aggregation**, then use its **Open dashboard speedtest** link. The carrier list should include every NR serving frequency reported by the modem, including secondary frequencies. These are separate from neighbors.

For the raw current status over SSH:

```sh
jq '{network:(.network|{nr_ca_active,nr_ca_count,carrier_components,total_bandwidth_mhz}),nr_carrier_aggregation}' /var/run/qmanager-inseego/status.json
```

CA depends on the network and can change with traffic, RRC state, signal and cell selection. The implementation checks the serving list against the primary RF/cell snapshot. Unsupported or inconsistent readings remain unknown. Secondary PCI, band, bandwidth and signal remain unknown when the firmware does not report them. `nr_ca_active` means multiple serving frequencies while RRC-connected; individual MAC SCell activation is not exposed by this firmware. An unknown secondary bandwidth is not zero and is not copied from the primary.

## 8. Recover an interrupted or refused update

1. Reconnect over root SSH. Keep the box powered.
2. Read the recorded release and the update log:

   ```sh
   cat /data/qmanager-inseego/state/fx4k-release
   tail -80 /var/run/qmanager-inseego/fx4k-update.log
   ```

3. Check Internet access, available storage and whether another update is running. Retry once it has finished:

   ```sh
   /data/.fx4k-updates/fx4k-update --check
   /data/.fx4k-updates/fx4k-update
   ```

4. A failed package application attempts to restore the previous runtime. If the release marker stayed on the predecessor and opkg reports the new package as `unpacked`, the same updater command configures that package again.
5. For `this delta does not apply to the installed release`, record the complete release line and consult the supported release/predecessor in the release notes. Use the full baseline installer if needed; do not delete the marker, forge its hash, force a downgrade, or remove package databases.
6. If the updater reports a signature, checksum, compatibility or health-check failure, retain the log and any `/data/.fx4k-update.*` staging path named in its output for diagnosis.

The update preserves the existing authentication file and runtime configuration directories. Its installer checks the web service and native poller before committing the new release marker.

### If an attempted `.20-1` update failed with an opkg lock error

Package `.20-1` is withdrawn. Its installer called `opkg compare-versions` from inside opkg's own post-install lock. `.20-2` replaces that comparison with a local numeric version check. The `.19-1` release marker remains the supported predecessor.

Run the updater-refresh command and the update commands from step 3 to fetch the latest signed release; no package-database deletion or re-enrollment is needed. The updater installs the newer package even if `.20-1` was left unpacked. Confirm that the final release marker matches the published version and the verified completion message appears.
