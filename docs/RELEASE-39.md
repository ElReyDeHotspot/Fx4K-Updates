# Firmware OTA defaults to OFF — 0.1.35+inseego.39-1

After this update, QManager applies firmware **OTA OFF** once on each supported device, including previously enabled devices. It uses the existing reversible URL redirect, disables automatic polling, and verifies the redirect, startup protection and normal updater service before recording completion. It does not reboot the router or stop `fotad`. QManager’s signed update feed remains available.

The one-time policy runs in a background worker after service binding, waits for the update/network locks and retries temporary initialization failures. A busy/unknown updater or foreign configuration is left untouched; the UI reports verified state rather than claiming protection that has not completed. Pending defaults retry on the next QManager service start/bind and through a bounded initialization retry loop.

Clients can turn firmware OTA ON afterward in System. A private completion marker ensures later boots and updates preserve that explicit choice. Original FOTA URLs and polling preferences remain restorable through the existing toggle. Speedify remains an optional add-on with its GUI card at the top of WAN Bonding.

Validation: 21 isolated OTA tests cover fresh and previously enabled defaults, later explicit ON persistence, busy-updater refusal, exact URL restoration, ownership checks, polling read-back and reload failure recovery. See [verification](../verification/release-39.json) for build and device results.
