# Wi-Fi WAN for eSIM setup — 0.1.35+inseego.29-2

Open **Local Network > Wi-Fi WAN**, scan or enter an upstream 5 GHz WPA2 network, enter its password and confirm connection. Wait for Internet verification. Open **Cellular > Settings > Setup eSIM**; Wi-Fi WAN is selected automatically when ready. Enter the carrier activation code and download normally.

The download uses a loopback CONNECT proxy bound to the Wi-Fi IPv4 address. Its resolver runs in a private mount namespace with upstream DHCP DNS; host DNS and modem-agent certificate handling are retained. The controller repairs owned routes after native WAN hotplug, and blocks source-route fallback. It waits for Wi-Fi recovery after SIM preparation before sending the activation code.

Wi-Fi is preferred for IPv4, including LAN traffic through the existing WAN firewall zone and mwan3 policy. IPv6 keeps the existing WAN policy and may still use cellular. Both router APs remain available; the 5 GHz AP shares its radio/channel with the upstream connection. Initial support is scoped to the tested FX4210 firmware 2.27.1 SVN 7, 5 GHz WPA2 networks and non-overlapping upstream/LAN subnets. Enterprise authentication, captive portals and WPA3-only networks are not supported.

**Disconnect Wi-Fi WAN** restores the saved WAN settings and priorities. The derived WPA2 key is root-private and can be reused without retyping the password; it is never returned by the API. The form clears the entered password after acceptance. Startup resumes enabled connections without using the firmware's generic Wi-Fi reload.

## Validation

On the connected FX4210, the upstream station associated, acquired DHCP and carried validated HTTPS to two sites while cellular data was disabled and cellular IPv4 default routes were absent. The T-Mobile SM-DP+ server was reached through the Wi-Fi tunnel and presented its GSMA RSP certificate. Both local APs remained active. Cellular data was restored after the test.

The T-Mobile profile was already installed. No second profile download or carrier activation transaction was performed; generic HTTPS validation does not validate the SM-DP+ server's private GSMA certificate chain. The bundled modem-agent keeps its existing eSIM TLS behavior.

Automated validation covers eSIM route selection/readiness, secret redaction, route ownership, fail-closed routing, private DNS configuration, source-route cleanup and existing SIM/CA regression checks. The frontend is built as a static export and exercised with browser fixtures and the installed UI.

The published signed update was installed through the enrolled update client. The installed UI passed scanning, confirmed connection, Internet testing, disconnect with WAN-priority restoration, saved-key reconnection and automatic Wi-Fi eSIM-route selection. The startup resume worker was restarted and verified without rebooting the router. The installed runtime repeated the cellular-off HTTPS test successfully. Cellular IPv4 passed after registration settled and a retry; IPv6 passed. Final state: T-Mobile eSIM on Slot2, mobile data enabled, Wi-Fi WAN connected. Existing TTL/HL chain rules and IPv6 ICMPv6/HL255 exclusions were retained.

See [machine-readable verification](../verification/release-29.json). No private Wi-Fi key or carrier activation code is included in the release artifacts.

## Follow-up: SIM switching with Wi-Fi WAN enabled

The installed UI completed T-Mobile eSIM → physical Slot1 → T-Mobile eSIM. Both SIMs passed IPv4 and IPv6 Internet checks after cellular registration and retrying connection checks. Wi-Fi association stayed active, the upstream address stayed the same, and interface uptime continued increasing.

**Wi-Fi Internet was interrupted during switching: 19 of 43 HTTPS probes failed.** The final Wi-Fi HTTPS check returned 200. This release has not demonstrated uninterrupted Wi-Fi Internet through SIM transitions. The cause remains under investigation; this follow-up publishes test evidence and does not contain a runtime fix. The earlier standalone cellular-data-off test passed, but it did not exercise the full physical/eSIM switching sequence.

See the [sanitized SIM switching test report](../verification/release-29-sim-roundtrip.json), including relative sample times and outcomes. Final state: T-Mobile eSIM active on Slot2, cellular IPv4/IPv6 working, Wi-Fi WAN connected and passing HTTPS.

The DNS interruption described above is fixed in [0.1.35+inseego.30-2](RELEASE-30.md), with 87/87 successful HTTPS probes in the installed full SIM-switching test.
