# QManager 51-3

100% is the default for the Internal battery control. The router manages charging under its normal policy until a user selects 20%, 50%, or 80%.

Selecting 100% again returns charging to the router. If QManager previously paused charging, it waits for the battery and power supply to be ready and checks the temperature and battery fault readings before releasing the pause. Existing lower limits carry over when the update is installed.

The controller passed 19 simulated scenarios, including a fresh install, retained lower presets, and a delayed return to stock charging. All four presets were checked in the dashboard with sample telemetry. The signed package was installed on a connected FX4210. The router stayed up and kept its saved charge limit.

51-3 supports all 55 enrollment paths available through the previous signed feed. See [verification results](../verification/release-51-3.json).
