# Onboard and enroll a box

This repository provides signed **QManager software updates** for the qualified **FX4210 with modem firmware 2.27.1 SVN 7**. QManager updates are separate from **Inseego router firmware / OTA**.

### Prepare the box

1. Connect to the router by Ethernet or Wi-Fi. Its usual address is `192.168.1.1`; use its actual address if changed, or its configured Tailscale address for remote access.
2. If QManager is missing, first install the qualified full **CustomGUI / SMT Offline Tool FX4210 deployment bundle** supplied with your installation. This repository supplies update packages; the initial full installer is distributed separately.
3. Open QManager and finish its login/setup. For an unrecognized older or modified installation, follow the [installation and recovery guide](UPDATING.md) before enrollment.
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

The check should report **Feed signature verified**, and installation should finish with **CustomGUI ... verified**. Compare the installed version with the [published feed](../feed/Packages) or [updates log](../UPDATES.md). The published package at this documentation update is **0.1.35+inseego.47-1**.

Reload QManager after verified completion; use **Ctrl+F5** if your browser keeps the old page. If an update is refused or interrupted, keep its log and follow the [update / recovery guide](UPDATING.md). Do not change the recorded release hash or disable signature verification to force an update.

### Update from QManager afterward

Open **System Settings → Software Update**, check for updates and use the QManager / CustomGUI update button. Automatic QManager updates are optional. **Inseego firmware OTA is a separate control and defaults to OFF** in this build.

[Back to quick specs](../README.md) · [Updates log](../UPDATES.md)
