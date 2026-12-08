# QManager 51-1

- Moves Inseego Speedtest into Network Status and places device uptime next to Network Mode on desktop.
- Puts the Internal battery controls in Device Information. Compatible firmware supports 20%, 50%, 80%, and 100% charge limits, with the current state of charge shown on the battery graphic.
- Keeps 5G Primary and Carrier Aggregation on the same desktop row. Dashboard cards stack on narrow screens.
- Adds WAN Manager diagnostics and monitoring interval and retry settings to Reboot Recorder.

## Validation

The USB-connected FX4210 completed eight native Inseego speed tests at a 50% charge limit, followed by a 15-minute observation period. Kernel uptime continued increasing and the reboot recorder logged zero new boots. The tested router continued to report 50% with charging paused.

The dashboard layout was checked at 320, 390, 1280, and 1440 pixels with sample telemetry. The signed package was installed on the test router and verified to preserve its charge-limit setting and boot.

This release accepts all 53 enrollment receipts supported by the previous public feed. Upgrade simulations reproduced the target runtime for 48 receipts with archived runtimes. The other five keep their existing legacy compatibility path.

See [validation results](../verification/release-51-1.json).
