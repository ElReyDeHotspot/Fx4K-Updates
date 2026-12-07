# Update QManager

This public repository provides signed IPK updates for already enrolled **FX4210 / FX4200 boxes running modem firmware 2.27.1 SVN 7**. The current published release is **0.1.35+inseego.50-5**.

## Update from QManager

1. Open **System Settings → Software Update**.
2. Click **Check for updates**.
3. Click **Update QManager / CustomGUI** when an update is available.
4. Keep the router powered while the installation finishes, then reload QManager.

Automatic QManager updates are optional. **Inseego firmware OTA** is a separate setting.

## Update an enrolled box from its root shell

Connect to your own router using its existing root access, then run:

```sh
/data/.fx4k-updates/fx4k-update --check
/data/.fx4k-updates/fx4k-update
cat /data/qmanager-inseego/state/fx4k-release
```

The check should report **Feed signature verified**. Installation should finish with **CustomGUI ... verified**. Compare the installed version with the [published feed](../feed/Packages).

The signed feed, public verification key and IPKs remain available at their existing paths. Signature verification and checks of the installed predecessor remain required.

## Installation, enrollment or repair

Use the **privately supplied Inseego Offline Tool**. Full Install uses its local installation bundle; Update QManager installs the latest signed update separately. USB/ADB and Tailscale operations use the tool's local enrollment files.

Enrollment scripts and download links are private. This repository does not distribute the Offline Tool, a full installer or enrollment downloads.

## If an update fails

Keep the router powered, save the error message, and use the privately supplied tool for repair. Do not edit the recorded release hash or disable signature verification. Existing settings and Tailscale installations are preserved by the signed update.

[Release notes](RELEASE-50.md) · [Updates log](../UPDATES.md) · [Quick specs](../README.md)
