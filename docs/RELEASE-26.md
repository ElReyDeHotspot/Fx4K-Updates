# 0.1.35+inseego.26-1

The eSIM APN selector now offers Automatic and Custom. The Simbase APN and optional roaming-guard presets have been removed. Existing saved APNs and modem settings are not migrated; changes occur only when the user applies settings. Requests from an old page for the removed preset are rejected before a job starts.

The activation-code form now explains a limitation of the bundled modem-agent: its direct download parser requires a nonempty MatchingID. A carrier may provision an EID-based profile with an empty MatchingID, but this agent cannot currently download it through its direct path. A completed carrier SIM-change receipt does not establish that the profile has been downloaded to the eUICC. Do not fabricate a MatchingID or force the unverified modem-assisted fallback.

This release does not add address-only downloads. The bundled agent is unchanged (SHA256 `831e0123f6e43feaaa36bd176a80c448eae5b5b9fd68fe0e36e73f7839edf38b`). Static inspection of `esim.ParseActivationCode` verified that its third dollar-delimited field must be nonempty; the direct download path calls this parser.

Validation: production frontend build and TypeScript; 17 eSIM, 8 physical-return, 5 UIM-slot, 2 SIM-readback and 9 SIM-selection tests; NR CA and version guards; runtime shell syntax; browser checks for exactly two APN options, removed preset controls, visible downloader limitation and supported-code validation. Package integrity and signatures are checked separately. No carrier profile was downloaded and no device APN or SIM selection was changed during this release.

Install through **System Settings > Software Update > Update CustomGUI**. The cumulative signed update accepts the earlier supported versions through `.25-1`.

Carrier reference: [T-Mobile SIM/eSIM setup](https://www.t-mobile.com/support/devices/sim-esim). Empty MatchingID flows are described in [GSMA SGP.22 v2.2](https://www.gsma.com/newsroom/wp-content/uploads/SGP.22_v2.2.pdf).
