# FX4200 / FX4210 board specification sheet

[Official datasheet (PDF)](https://static.inseego.com/us/download/fx4200-datasheet.pdf) · [Onboard / enroll a box](#onboard-and-enroll-a-box) · [Updates log](UPDATES.md)

Verified against the connected FX4210 on **December 4, 2026**. This sheet combines manufacturer specifications with read-only Linux inspection. It is a functional overview, not a PCB schematic or teardown. Firmware, carrier variants and usable resources can differ between units.

## Board overview

Solid connections group functional components; they do not establish undocumented internal buses or chip packaging.

```mermaid
flowchart TB
    subgraph Router["Inseego FX4200 product · FX4210 model"]
        Platform["Qualcomm Dragonwing FWA Gen 3 platform<br/>Linux board: SDXPINN IDP CPE V2 MOONRISE"]
        CPU["Application CPU<br/>4 × ARM Cortex-A55 · up to 2.208 GHz<br/>AArch64 / ARMv8"]
        RAM["Linux-visible memory<br/>1,612,972 KiB · approximately 1.54 GiB<br/>Physical DRAM capacity not independently verified"]
        Flash["NAND / MTD storage<br/>56 exposed partitions · 2 GiB allocated<br/>UBI system and data volumes"]
        Modem["Inseego RM4210 module<br/>Qualcomm Snapdragon SDX72 Modem-RF<br/>5G sub-6 GHz / LTE"]
        IPA["Qualcomm IP Accelerator<br/>Vendor IPA, GSI and client drivers<br/>Hardware traffic acceleration"]
        WiFi["Wi-Fi 7 · manufacturer: 2×2 MU-MIMO<br/>Board identifier includes QCN9224<br/>EHT capability visible to iw"]
        Ethernet["Ethernet<br/>2 × 2.5 GbE RJ45<br/>2 × 1 GbE RJ45"]
        USB["USB-C data: USB 3.1<br/>Separate USB-C PD power"]
        SIM["2 × physical nano-SIM<br/>Test unit also exposes an eUICC<br/>QManager supports physical/eSIM selection"]
        Platform --- CPU
        CPU --- RAM
        CPU --- Flash
        Platform --- Modem
        Modem --- IPA
        Platform --- WiFi
        Platform --- Ethernet
        Platform --- USB
        Modem --- SIM
    end
    Power["12 V / 2.5 A, 30 W adapter<br/>5050 mAh backup battery"] --- Router
    Antennas["4 external cellular SMA connectors<br/>Internal antennas"] --- Modem
```

## Hardware specifications

| Component | Specification | Evidence / qualification |
|---|---|---|
| Product / model | FX4200 / FX4210 | Manufacturer naming; connected model FX4210 |
| Platform | Qualcomm Dragonwing FWA Gen 3 | Manufacturer |
| Device-tree model | Qualcomm Technologies, Inc. SDXPINN IDP CPE V2 MOONRISE | `/proc/device-tree/model` |
| Device-tree compatible | `qcom,sdxpinn-idp`, `qcom,sdxpinn`, `qcom,idp` | `/proc/device-tree/compatible` |
| OpenWrt board identifier | `ap-sdxpinn-qcn9224-V1` | `/tmp/sysinfo/board_name` |
| Application CPU | Four ARM Cortex-A55 cores, ARMv8/AArch64 | Four `/proc/cpuinfo` entries; ARM implementer `0x41`, part `0xd05` |
| Maximum CPU frequency | 2,208,000 kHz per core | CPU0–CPU3 cpufreq limits; this is a maximum, not a constant operating frequency |
| CPU features | NEON/ASIMD, AES, PMULL, SHA1/SHA2, CRC32, atomics and half-precision features | Reported by the kernel; not a cryptographic performance benchmark |
| Linux-visible RAM | 1,612,972 KiB, approximately 1.54 GiB | `MemTotal`; excludes memory reserved outside Linux. Do not interpret this as the fitted DRAM chip capacity |
| Flash layout | NAND, 56 MTD partitions totalling 2,147,483,648 bytes (2 GiB) | `/proc/mtd`, MTD type; exposed partition allocation, not a raw flash-chip identification |
| System flash partition | `system`: 1,593,573,376 bytes | MTD55; contains UBI volumes |
| Mounted root filesystem | `ubi0:rootfs_b`, 333,468 KiB filesystem capacity | `df -k /`; active slot on the inspected firmware |
| Mounted persistent data | `ubi0:usrfs`, 675,100 KiB filesystem capacity | `df -k /data`; free space varies with installations |
| Firmware partition structure | Paired boot, modem, IPA firmware and other `_b` partitions | Observed partition names; this does not establish a safe flashing or rollback procedure |
| Modem module | Inseego RM4210 | Manufacturer |
| Cellular chipset | Snapdragon SDX72 Modem-RF System | Manufacturer. Internal `sdx75` build labels are retained as software identifiers, not substituted for the published modem model |
| Cellular technologies | 5G sub-6 GHz and LTE Cat 20 | Manufacturer; carrier, bands and aggregation depend on variant, firmware and network |
| Advertised peak cellular rates | Up to 7.5 Gbit/s download / 3 Gbit/s upload | Manufacturer theoretical maximum; **not measured throughput or SQM capacity** |
| Cellular antenna connectors | Four external SMA connectors | Manufacturer |
| Physical SIM slots | Two 4FF nano-SIM slots | Manufacturer |
| eSIM on this test unit | eUICC accessible through the integrated modem-agent workflow | Observed QManager integration; no EID, ICCID or subscriber details are published here |
| Wi-Fi | Wi-Fi 7, 2×2 MU-MIMO | Manufacturer; Linux reports EHT capabilities. Supported capability lists do not establish the currently selected channel width or active spatial streams |
| Wi-Fi board label | QCN9224 in the OpenWrt board identifier | Software label; package marking was not physically inspected |
| Ethernet ports | Two 2.5 GbE plus two 1 GbE RJ45 | Manufacturer; not a claim that every port is currently negotiating at its maximum |
| USB | USB 3.1 Type-C data and separate USB PD Type-C power | Manufacturer; RNDIS data interface observed on this unit |
| Location | Standalone GNSS | Manufacturer |
| Backup battery | 5050 mAh rechargeable Li-ion | Manufacturer; no runtime or battery-health measurement performed |
| Included adapter | 30 W, 12 V / 2.5 A | Manufacturer |
| Dimensions / mass | 210 × 140 × 54 mm; 1.47 kg | Manufacturer |
| Temperature | 0–40 °C normal operation; −10–50 °C with limitations | Manufacturer; limitations depend on the product documentation |

## Running software and queue-management capability

| Item | Verified value / consequence |
|---|---|
| Firmware identifiers | HLA 2.27.1; OS 5.15.1.2; App 1.083.1.6, build 774 |
| Kernel | Vendor Linux `5.15.153-perf-HLA_2.27.1_OS_5.15.1.2_App_1.083.1.6_774-dirty`, SMP PREEMPT, AArch64 |
| OpenWrt userspace | 23.05.4, `r24012-d8dd03c46f` |
| OpenWrt target / package architecture | `sdx75/generic` / `aarch64_cortex-a53`; the package architecture name does not override the observed Cortex-A55 CPU identification |
| Traffic-control utility | `tc-full`, iproute2 6.2.0; libbpf 1.2.2 |
| HTB shaping | Built in: `CONFIG_NET_SCH_HTB=y` |
| FQ-CoDel active queue management | Built in: `CONFIG_NET_SCH_FQ_CODEL=y` |
| Ingress hooks and IFB | Built in: `CONFIG_NET_SCH_INGRESS=y`, `CONFIG_IFB=y` |
| Redirect actions | Built in: `CONFIG_NET_CLS_ACT=y`, `CONFIG_NET_ACT_MIRRED=y` |
| Matchall / U32 classifiers | Built in; flower classifier is disabled |
| CAKE | Disabled: `# CONFIG_NET_SCH_CAKE is not set` |
| External kernel modules | `CONFIG_MODVERSIONS=y`, `CONFIG_MODULE_SIG_FORCE=y`: matching ABI and trusted signatures are required |
| IPA drivers present | `ipam`, `gsim`, `ipa_clientsm`, `ecmipam`, `rndisipam`, `ipanetm` |
| Existing modem queue tree | Multi-queue root with vendor `rmnet_sch` children on `rmnet_data1`; QManager SQM retains this tree |
| Vendor Ethernet QoS utility | `eth-qos` exists. `info eth0` and `info eth1` returned `emac_qos_supported: 0`; `eth2` had no corresponding QoS-info node. A usable hardware shaping API has **not** been established |

## SQM and IPA traffic paths

The software path below is the intended QManager SQM path. It preserves the native WAN root queue tree, uses separate IFBs for upload/download, and does not change TTL, hop limit, netfilter marks or Zapret rules. The accelerated path is shown separately because its traffic may bypass Linux queue hooks; coverage must be checked with real clients.

```mermaid
flowchart LR
    Client["LAN / Wi-Fi / USB client"] --> Forward["Linux forwarding / existing firewall<br/>Existing Traffic Engine hooks retained"]
    Forward --> Egress["Selected WAN egress hook"]
    Egress --> Up["Owned upload IFB<br/>HTB rate limit → FQ-CoDel"]
    Up --> Native["Original WAN root queue<br/>Native rmnet_sch retained on cellular"]
    Native --> Cell["Modem / cellular network"]
    Cell --> Ingress["Selected WAN ingress hook"]
    Ingress --> Down["Owned download IFB<br/>HTB rate limit → FQ-CoDel"]
    Down --> Return["Linux forwarding back to client"]
    Return --> Client
    Client -. "Possible hardware fast path" .-> IPA["Qualcomm IPA acceleration<br/>Software queue coverage not guaranteed"]
    IPA -.-> Cell
```

### What this means for an A bufferbloat target

HTB caps bandwidth; FQ-CoDel separates flows and manages excessive queue delay through ECN/drop decisions. Neither supplies a permanent A grade by itself. Rates must stay below the connection's available capacity. Cellular capacity can change with signal, scheduling, congestion and carrier aggregation, so a fixed limit that works now can stop controlling the bottleneck later.

CAKE cannot be enabled on this kernel merely by installing a userspace executable or changing the UI. Native CAKE needs its kernel scheduler built in, or an ABI-compatible module signed with a key this kernel trusts. A userspace network appliance implementing similar algorithms would be a different forwarding architecture and is not a drop-in `tc cake` replacement. IPA is useful for accelerated forwarding, but its presence does not establish CAKE support or an accessible equivalent AQM implementation.

Actual SQM validation and its limits are recorded in [release 35](docs/RELEASE-35.md) and [machine-readable verification](verification/release-35.json). Do not infer gigabit shaping performance from Ethernet link speeds, the number of CPU cores or advertised modem rates.

## Evidence and sources

The device-side inspection used `uname`, `/proc/cpuinfo`, cpufreq sysfs, `/proc/meminfo`, device tree, `/etc/openwrt_release`, `/proc/mtd`, `df`, `iw`, `tc`, `/proc/config.gz`, `lsmod` and read-only `eth-qos info`. No flash writes, kernel replacement or acceleration settings were changed for this specification sheet. Subscriber identifiers, SSH keys and passwords are omitted.

- [Inseego FX4200 product specifications](https://inseego.com/resources/product-documentation/wavemaker-fx4200/user-guide/product-specifications-and-regulatory-information/product-specifications/)
- [Inseego FX4200 product page](https://inseego.com/products/routers-gateways/fx4200/)
- [Inseego FX4200 datasheet](https://static.inseego.com/us/download/fx4200-datasheet.pdf)
- [Linux CPU part identifiers: Cortex-A55 is 0xD05](https://github.com/torvalds/linux/blob/v5.15/arch/arm64/include/asm/cputype.h)
- [Linux HTB scheduler](https://github.com/torvalds/linux/blob/v5.15/net/sched/sch_htb.c)
- [Linux FQ-CoDel scheduler](https://github.com/torvalds/linux/blob/v5.15/net/sched/sch_fq_codel.c)
- [Linux CAKE scheduler](https://github.com/torvalds/linux/blob/v5.15/net/sched/sch_cake.c)
- [Linux IFB implementation, including reinjection paths](https://github.com/torvalds/linux/blob/v5.15/drivers/net/ifb.c)
- [Kernel module signing requirements](https://docs.kernel.org/admin-guide/module-signing.html)
- [Qualcomm SDK QoS reference](https://docs.qualcomm.com/doc/80-79289-1/80-79289-1_REV_AB_Telematics_SDK_API_Reference_v1_63_9.pdf): platform-specific API documentation; its existence is not proof those services are exposed on this FX4210 firmware.

---

## Official datasheet

[Download the Inseego FX4200 datasheet (PDF)](https://static.inseego.com/us/download/fx4200-datasheet.pdf).

## Onboard and enroll a box

This repository provides signed **QManager software updates** for the qualified **FX4210 with modem firmware 2.27.1 SVN 7**. QManager updates are separate from **Inseego router firmware / OTA**.

### Prepare the box

1. Connect to the router by Ethernet or Wi-Fi. Its usual address is `192.168.1.1`; use its actual address if changed, or its configured Tailscale address for remote access.
2. If QManager is missing, first install the qualified full **CustomGUI / SMT Offline Tool FX4210 deployment bundle** supplied with your installation. This repository supplies update packages; the initial full installer is distributed separately.
3. Open QManager and finish its login/setup. For an unrecognized older or modified installation, follow the [installation and recovery guide](docs/UPDATING.md) before enrollment.
4. Confirm root SSH access and router Internet access to GitHub. Use the router's root password; it can differ from the QManager login password.

From PowerShell, connect to the box:

```powershell
ssh root@192.168.1.1
```

### Enroll an existing installation

Run this command **inside the router's root shell**, not directly in Windows PowerShell. It checks the device, initialized installation, pinned script checksum and signed feed. An installation without a release receipt must match the qualified `.19` baseline. No GitHub account or token is needed.

```sh
( umask 077; f=$(mktemp /tmp/fx4k-enroll.XXXXXX) || exit 1; trap 'rm -f "$f"' EXIT; curl -q -fsS --proto '=https' 'https://raw.githubusercontent.com/ElReyDeHotspot/Fx4K-Updates/189dda1eaf605236c20a8d08230aa988aa040f3a/setup/enroll-fx4k.sh' -o "$f" && printf '%s  %s\n' '80a657e75f4bf13d7e45bdb9eba6e09557ea5c65374038d9aad3a9ad95c3ff7e' "$f" | sha256sum -c - && sh "$f" )
```

Wait for **Fx4K Updates enrollment verified**. Enrollment prepares the updater; run the update commands below to install the latest signed QManager package. Already enrolled boxes can go straight to that step.

### Install the latest signed QManager update

```sh
/data/.fx4k-updates/fx4k-update --check
/data/.fx4k-updates/fx4k-update
cat /data/qmanager-inseego/state/fx4k-release
```

The check should report **Feed signature verified**, and installation should finish with **CustomGUI ... verified**. Compare the installed version with the [published feed](feed/Packages) or [updates log](UPDATES.md). The published package at this documentation update is **0.1.35+inseego.47-1**.

Reload QManager after verified completion; use **Ctrl+F5** if your browser keeps the old page. If an update is refused or interrupted, keep its log and follow the [update / recovery guide](docs/UPDATING.md). Do not change the recorded release hash or disable signature verification to force an update.

### Update from QManager afterward

Open **System Settings → Software Update**, check for updates and use the QManager / CustomGUI update button. Automatic QManager updates are optional. **Inseego firmware OTA is a separate control and defaults to OFF** in this build.

## More information

- [Updates log](UPDATES.md)
- [Detailed update and recovery guide](docs/UPDATING.md)
- [Standalone hardware specification sheet](docs/FX4200-SPECIFICATIONS.md)
- [Feed packages, source layout and building](docs/BUILDING.md)
