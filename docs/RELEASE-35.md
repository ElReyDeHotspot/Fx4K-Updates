# HTB + FQ-CoDel SQM and bufferbloat tests — 0.1.35+inseego.35-4

**Local Network > SQM** provides explicit WAN selection, upload/download limits in kbit/s, Apply/Disable, an optional boot preference, and live queue byte/packet/drop/backlog counters. SQM remains off on devices without saved settings. This update does not enable SQM fleet-wide.

The implementation redirects selected-WAN ingress and egress through two owned IFBs, each with an HTB rate limiter and FQ-CoDel leaf queue. It retains the modem's original multi-queue/`rmnet_sch` tree. It refuses to take over pre-existing ingress/clsact hooks, uses interface aliases and an ifindex ownership record, removes only its own filters and interfaces, and monitors WAN recreation. Changes use QManager authentication, origin protection, confirmation and shared deployment/network locks. Failed attachment retains the previous saved settings and attempts to restore the previous active configuration. It does not change Zapret/Traffic Engine configuration, packet marks, TTL/HL, firmware OTA or IPA acceleration settings.

The **Test bufferbloat** button measures idle ICMP RTT, then RTT during public iPerf download and upload traffic bound to the selected WAN. It retains the current SQM settings and runs asynchronously. Public server availability can prevent a result. A transfer is bounded by both a deadline and byte limit; a test uses at most 256 MiB download plus 64 MiB upload payload, with additional protocol overhead. The page requires confirmation before generating this traffic.

The last before/after results are kept in volatile runtime storage for this boot. A test counts as after only when SQM is active on the tested WAN. The indicative grade uses the worse mean delay increase: A+ <5 ms, A <30 ms, B <60 ms, C <200 ms, D <400 ms, otherwise F. Loads shorter than five seconds or ping loss above ten percent are ungraded. Missing/failed loads and insufficient replies produce an error, never a successful grade. These thresholds follow [Waveform's published grading bands](https://www.waveform.com/tools/bufferbloat), but the router ICMP/iPerf procedure is **not** Waveform's browser test or a certification of every forwarded/accelerated client flow.

## Connected FX4210 pre/post test

The selected cellular WAN was `rmnet_data1`. The before test had SQM off; the after test used **10,000 kbit/s download / 2,000 kbit/s upload**.

| Measurement | Before | After |
|---|---:|---:|
| Indicative grade | C | A |
| Idle mean RTT | 58.3 ms | 48.3 ms |
| Added mean RTT during download | +11.3 ms | +12.4 ms |
| Added mean RTT during upload | +86.4 ms | +24.3 ms |
| Reported download throughput | 132.72 Mbit/s | 8.91 Mbit/s |
| Reported upload throughput | 4.12 Mbit/s | 2.22 Mbit/s |

An earlier completed after test returned A+ with +0.7 ms download and −8.3 ms upload added mean RTT; the final installed-button test above returned A. Negative deltas reflect variation between sampling windows, not negative latency. The grade clamps the worst increase to at least zero. Mean-based grades can coexist with occasional latency spikes; detailed p95 readings are retained in the verification JSON. Timed-out iPerf tests use the available end summary; upload sender measurements can include data queued in socket buffers and differ from the exact HTB rate. Test-server location, cellular scheduling and short sample windows limit precision. This deliberately conservative configuration trades substantial peak download throughput for low measured loaded delay; it is not a maximum-throughput tuning claim.

```mermaid
xychart-beta
    title "Added mean latency on cellular (ms)"
    x-axis ["Before download", "Before upload", "After download", "After upload"]
    y-axis "Added RTT, clamped at zero" 0 --> 100
    bar [11.3, 86.4, 12.4, 24.3]
```

Separate on-device network-namespace tests verified IPv4/IPv6 upload/download shaping, foreign-hook refusal, repeat activation and cleanup. At configured 5/9 Mbit/s, measured payload rates were about 4.63/8.60 Mbit/s for IPv4 and 4.71/8.39 Mbit/s for IPv6. A workstation USB-LAN forwarding test independently measured about 9.0 Mbit/s download under a 10 Mbit/s limit. ADB transport disappeared before its upload check completed; the router's kernel boot ID remained unchanged, access recovered after restarting the workstation ADB server, and temporary test routing and queues were removed. Forwarded-client upload coverage and a full client-side Waveform grade remain unverified.

Public-server failures encountered during development are not counted as passing performance tests. The installed test-button check may legitimately end with an unavailable-server error; that verifies error handling, not a new bufferbloat grade. The completed pre/post measurements above came from the same native test worker on the connected box. Final installation, browser controls, test-button behavior, queue counters and preservation checks are recorded in [verification/release-35.json](../verification/release-35.json). Read the [FX4200 specification sheet and diagrams](FX4200-SPECIFICATIONS.md) for hardware/kernel details, CAKE restrictions and IPA considerations.

CAKE cannot be added to this firmware simply by supplying a userspace binary: its kernel scheduler is disabled, and external modules require a matching ABI and trusted signature. IPA accelerates forwarding but is not CAKE/FQ-CoDel. The vendor `eth-qos` utility reported hardware QoS unsupported on the checked Ethernet interfaces; no acceleration controls were changed. An A/A+ router-side result must still be cross-checked from an actual client because IPA paths can bypass software hooks.

Final .35-4 installed-browser checks passed: the confirmed test button completed with grade A, both queue counters increased, Disable removed owned IFBs/hooks and restored the exact native WAN queue tree, and reapply left cellular SQM active at 10/2 Mbit/s with boot startup disabled. OTA stayed OFF, the kernel boot ID stayed unchanged and IPv4/IPv6 mangle hashes were unchanged throughout these browser actions.
