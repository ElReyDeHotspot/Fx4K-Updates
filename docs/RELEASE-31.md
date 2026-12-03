# Firmware OTA — 0.1.35+inseego.31-3

Use **System Settings > Firmware OTA**. OFF redirects the configured production, test and node-update addresses to `https://127.0.0.1:9` and disables automatic polling. ON restores the original configurations and saved polling setting; confirmation warns that firmware checks and installation can resume.

The validated FX4210 firmware uses `/opt/nvtl/bin/nuad` for checks/downloads and `/opt/nvtl/bin/fotad` for installation. The preferred carrier configuration is `/data/nvtldata/data/branding/etc/nua/config.xml`; `/opt/nvtl/etc/nua/config.xml` is its fallback. Both contain 19 configured URL entries on the tested box. QManager saves private original copies and uses reversible bind mounts for the modified views. Vendor files remain intact.

The toggle reloads NUA after changing its configuration. Its normal initialization can take several minutes. It leaves FOTA, modem services, global watchdog settings and the four vendor startup entries intact. Own S94 runlevel hooks restore the URL views before normal NUA startup. The UI verifies owned mounts, configuration hashes, hooks and that the updater process started after the overrides were mounted.

A busy or unrecognized firmware update state prevents changing the setting. Unknown configurations/mounts/hooks and invalid backups are refused. Partial failures are reported for attention. This targets the recognized firmware configuration; factory reset or a firmware change can remove or invalidate protection. It does not cancel an already downloaded firmware installation.

Signed QManager updates use a separate client and remain available. SIM selection, APNs and TTL/HL rules are untouched. No firmware check, download or install command is invoked to test this feature.

Sixteen isolated tests cover restoration, both configurations, boot ordering, authentication/origin, readback failures, busy states, unknown mounts/configurations and recovery. Connected-device results are recorded in the release verification file. Earlier agent-shutdown prototypes were abandoned and are not the released mechanism. The cause of the earlier unplanned kernel reboot was not established.

The final signed .31-3 package passed the installed browser OFF/ON/OFF cycle, exact configuration restoration and polling readback. A planned reboot retained all 38 overrides, OTA OFF and both native services; polling remained 0. The four vendor startup hashes matched their originals and global watchdog settings remained enabled with interval 300 seconds. IPv4 and IPv6 HTTPS each returned HTTP 200. The enrolled key verified the signed QManager feed while firmware OTA was OFF.
