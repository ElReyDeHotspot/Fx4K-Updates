# Automatic QManager updates, Live Traffic and block lists — 0.1.35+inseego.42-1

## Two separate update controls

**QManager Software Updates** updates the dashboard and tools using the existing signature-verified update client. Optional **Automatic QManager updates** is OFF by default. After confirmation, select every 24 hours, every 3 days or weekly. The first check waits five minutes after enabling and startup. Failures retry after an hour; the selected schedule and next attempt persist across reboot. Only newer signed versions are eligible. A busy or unverified Inseego firmware updater defers automatic installation. Disabling the option stops future automatic installs and leaves an already-started installation to finish. Downloads use the active Internet connection, including cellular data, and briefly restart QManager without rebooting the router.

**Inseego Router Firmware Updates (OTA)** controls the manufacturer’s firmware updater separately. The existing one-time default-OFF policy remains included. Neither QManager update preference calls the firmware allow/block actions. A later deliberate firmware OTA ON choice remains a separate saved preference.

## Live Traffic

Enable **Local Network > Live Traffic** to collect local traffic metadata in RAM. The default is OFF. Monitoring resumes after reboot if enabled, but history resets on collector restart/reboot; no packet payload or PCAP files are stored. Use compact units or raw byte values, session or last-hour totals, live WAN graphs, observed devices/applications, recent connections and CSV export. One-hour summaries use bounded minute buckets; recent flows and graph samples are bounded. Local CSV export contains the displayed metadata only.

WAN totals read cellular/Wi-Fi WAN interface counters, including router-originated traffic and transport overhead. Per-device/application totals use observed Internet flow counters plus conntrack destroy events; existing flows are baselined at collection startup to avoid counting prior history. Application/website labels use observed ordinary DNS replies and a local known-domain dictionary. Shared destinations are left ambiguous instead of assigning them to an arbitrary website. Encrypted DNS/VPNs and hardware acceleration can hide or delay attribution; a coverage notice makes that limitation explicit. Counts include protocol overhead and do not claim decrypted HTTPS contents or complete byte-for-byte per-website attribution. Acceleration is not disabled.

## Block lists

Both website/domain and device rules are supported and OFF by default. Domain entries cover the name and subdomains for clients using router DNS. Common website groups show their expanded related domains for review. DNS rules can be bypassed by encrypted DNS, VPNs or already-established sessions. Device rules are based on MAC addresses and block forwarded Internet access while retaining router management and local LAN access. Randomized/changed MAC addresses can bypass a device entry.

Validated domain rules live only in QManager’s owned extra dnsmasq file. Syntax is checked before restarting DNS. Device rules use owned IPv4/IPv6 forwarding chains, preserve an early local-LAN return, and retire only affected clients’ conntrack entries. Failure restores the previous configuration and rules; unknown files/chains are refused. Saved blocks resume at boot and reconcile after native firewall regeneration. No host mangle, TTL/HL, zapret2, SIM or APN settings are changed.

## Validation

Unit coverage includes automatic-update opt-in/authentication/origin/schedule/version/backoff/firmware-busy behavior, flow parsing/baselining/counter resets/DNS ambiguity/compressed DNS bounds/ICMP identity and block-list validation/ownership/rollback/LAN exception/large status responses. Desktop and mobile browser fixtures verify opt-in confirmation, update-type separation with Inseego OTA OFF, raw bytes, monitoring, website/device/group blocks and CSV export.

The signed 42-1 package was installed on the Ethernet-connected FX4210 with supported 2.27.1 SVN 7 firmware. All 1,100 changed files matched the package after installation. The installed collector measured WAN and device bytes and identified a controlled example.com HTTPS connection using its observed DNS answer. The deployed page passed raw-unit selection, CSV export, confirmation cancellation and 375px layout checks. A temporary isolated test client verified Internet blocking through the authenticated API, retained router access and restoration after removal. A reserved .invalid domain returned blocked IPv4 and IPv6 answers; the IPv6 device chain was verified, without claiming an end-to-end IPv6 Internet test. Blocking remained enabled through a reconciliation cycle. The router did not reboot; existing configuration files and both mangle tables were unchanged. Monitoring and blocking were restored to their original OFF preferences, and temporary clients were removed.

Shared update/network locks can briefly reject a block-list request while another utility such as Speedify is reconciling its rules. The page reports a retry message; retry after that operation finishes. This occurred during hardware verification and succeeded on retry. Final signed installation checks are recorded in [verification](../verification/release-42.json).

An 80% battery charging cap was investigated read-only. This firmware exposed battery telemetry but no confirmed charging-threshold control; no charge-limit option or raw MCU write is included.
