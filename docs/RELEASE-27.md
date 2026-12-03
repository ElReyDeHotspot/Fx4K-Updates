# 0.1.35+inseego.27-1

QManager now accepts carrier address-only activation with a blank MatchingID. For the T-Mobile QR supplied for this change, the decoded activation string is:

```
LPA:1$cust-005-v4-prod-atl2.gdsb.net$
```

The activation form accepts that string, `1$cust-005-v4-prod-atl2.gdsb.net$`, or the hostname alone. The latter two normalize to the same complete LPA string. No token is invented or substituted. Existing activation codes containing a MatchingID continue to work. The carrier must have prepared the profile for the target eUICC EID; acceptance of the code does not establish that the carrier will authorize or complete a download.

## Agent change

The owner-supplied agent's source repository was inaccessible. This release therefore includes a focused, hash-guarded four-byte ARM64 compatibility patch to `esim.ParseActivationCode`, rather than a source rebuild. The original parser required a nonempty MatchingID before trimming it. The patch allows that field to be empty while retaining field-count, version and hostname-presence checks. The existing download path encodes a blank MatchingID as DER `80 00` inside the eUICC authentication context.

`tools/patch_modem_agent.py` reproduces the patch only for the exact original SHA256. `runtime/modem-agent-patch.json` records original and patched hashes, offset, instruction bytes and purpose. TLS, eUICC authentication, carrier authorization and profile installation code are unchanged.

## Verification and limits

- Original and patched binaries run under ARM emulation, stopped before `main.main`. The original rejects the exact blank-ID QR; the patched parser accepts it. Both accept an existing token and reject invalid versions, missing fields and missing addresses. The actual native DER encoder produces `80 00` for an empty MatchingID. These probes never call a download function or access a modem.
- Eighteen isolated eSIM bridge tests cover exact normalization, argument forwarding, both router and workstation proxy routes, secret cleanup and the retained APN behavior. Existing physical-return, UIM-slot, SIM-readback, SIM-selection, NR CA and version tests pass.
- Production frontend/TypeScript, simulated browser submission and signed package checks are performed before publication.
- Live validation on December 3, 2026: signed update from `.25-1` to `.27-1` succeeded over the workstation USB proxy. The exact blank-ID T-Mobile QR downloaded successfully (exit 0, complete, 100%, LoadBoundProfilePackage succeeded). Fresh eUICC readback increased the profile count from 1 to 2 and reported profile ID 2, provider T-Mobile, name CONVSIM5G_Adaptive, ICCID suffix 1301, disabled. The original factory profile remained active. No profile enable, APN change, SIM switch or reboot was performed. Cellular registration/data on the new profile were not tested.

Install through **System Settings > Software Update > Update CustomGUI**. The signed cumulative update accepts the earlier supported versions through `.26-1`. Simbase presets remain removed; Automatic and Custom APN remain available.
