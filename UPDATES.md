# Updates log

[Board spec sheet and onboarding](README.md) · [Update and recovery guide](docs/UPDATING.md)

The three latest signed QManager updates. [View the package feed](feed/Packages) for the published version.

## Current update: 0.1.35+inseego.51-3

- Defaults to the router’s normal charging up to 100%.
- Makes charge limits of 20%, 50%, and 80% opt-in, with 100% to return to normal charging.
- Carries existing lower charge limits forward when updating.

See [battery charging defaults and validation](docs/RELEASE-51-3.md).

## Previous update: 0.1.35+inseego.51-2

- Moves Device Uptime above Network Mode and fits Speedtest below it.
- Aligns Device metrics to the right of Carrier Aggregation on desktop.
- Preserves the installed charge limit and all 54 existing upgrade paths.

See [dashboard layout and validation](docs/RELEASE-51-2.md).

## Previous update: 0.1.35+inseego.51-1

- Adds battery charge limits and moves battery controls into Device Information.
- Groups Network Mode, device uptime, and Inseego Speedtest in Network Status.
- Adds WAN monitoring settings and diagnostics to Reboot Recorder.
- Completed eight native Speedtests and a 15-minute reboot watch at a 50% charge limit.

See [dashboard changes and validation](docs/RELEASE-51.md).

[License notices and GNU source materials](docs/LICENSING.md).
