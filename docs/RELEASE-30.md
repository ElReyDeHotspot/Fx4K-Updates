# Wi-Fi DNS continuity during SIM switching — 0.1.35+inseego.30-2

The Wi-Fi eSIM download proxy could remain associated with its upstream network while hostname-based HTTPS stopped during a SIM change. The firmware replaces `/tmp/resolv.conf.d/resolv.conf.auto` atomically. A private bind mount over that individual file lost its name after replacement, and the proxy began using the cellular resolver. Packet headers showed Wi-Fi requests going to the modem's DNS address; IP-based HTTPS continued working.

The helper now validates the firmware resolver target, mounts a root-private tmpfs over the resolver directory within its own mount namespace, copies the Wi-Fi DHCP resolvers there and makes the private directory read-only. Host DNS and firmware files remain in the host namespace. Modem-agent certificate handling and the CONNECT tunnel's TLS pass-through are retained.

The runtime records the helper hash used to start its proxy. Installation restarts an enabled Wi-Fi worker when that hash changes, so the replacement helper becomes active automatically. Normal web rebinding keeps a current, running proxy.

## Validation

Two Linux kernel integration tests verify that successive host atomic resolver replacements cannot change the proxy's private DNS and that an unexpected resolver target fails closed. A side-by-side candidate test on the connected FX4210 recorded 22/22 successful HTTPS probes through the fixed proxy, while the original proxy failed 10 of the same 22 samples during the return to T-Mobile eSIM. Both cellular IP families passed after registration retries.

The signed package was installed through a local feed before publication, with signature verification against the enrolled public key and opkg package checks. The installed QManager buttons completed T-Mobile eSIM → physical Slot1 → T-Mobile eSIM. All **87/87 Wi-Fi HTTPS probes passed**, with zero association drops, zero WAN-down samples, unchanged upstream address and continuously increasing interface uptime. Both physical Slot1 and the final T-Mobile eSIM passed cellular IPv4 and IPv6 tests after registration retries. Normal web rebinding retained the current proxy process.

An earlier USB outage coincided with a device reboot. Wi-Fi was rescanned and verified before the monitored test; this result measures continuity during SIM switching after Wi-Fi is connected. The test did not exercise a new eSIM download or claim continuous-transfer performance between samples.

Final state: T-Mobile eSIM on Slot2, cellular data enabled, Wi-Fi WAN ready. Existing TTL/HL rules and IPv6 ICMPv6/HL255 exclusions were retained. See the [sanitized verification report](../verification/release-30.json).

No new carrier profile was downloaded. The installed T-Mobile profile is reused for SIM switching tests.
