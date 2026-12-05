# Home network mode controls - 0.1.35+inseego.47-1

Home's Network Status card includes Auto, LTE, NSA and SA controls. Selecting a choice is a draft until Apply mode is pressed. The saved OEM preference is shown separately from the existing live serving-network display. Refresh mode reloads the OEM preference. Changing mode may briefly disconnect cellular service; SA requires compatible carrier coverage and SIM provisioning.

The mapping follows the shipped OEM cellular settings and its combined sysinterface.modem.radiotechnologies.set_preferred_technmode operation:

| QManager mode | OEM techs | OEM NR disable mode | Behavior |
| --- | --- | --- | --- |
| Auto | 48 | 0 | LTE and 5G NSA/SA automatic |
| LTE | 16 | 0 | LTE only |
| NSA | 48 | 2 | LTE anchor/fallback and 5G NSA; SA disabled |
| SA | 32 | 1 | Standalone 5G only |

Existing OEM combinations outside these presets show Custom OEM setting. Reading them never changes them. LTE is recognized even when a dormant NR preference is retained. Apply validates the choice and the current revision before writing. A no-op makes no write; native errors or mismatched readback request the exact prior OEM pair and report recovery status. Commands use the existing verified native socket helper, authenticated same-origin CGI and serialized network worker. No boot-time mode override is added.

Go regression tests cover preset mapping, unknown/stale requests, no-op writes, exact recovery and custom/LTE status decoding. The connected FX4210 accepted each of LTE, NSA, SA and Auto with matching OEM preference readback. Auto was restored. A recorded full cycle preserved enabled LTE/NSA/SA band masks, saved QManager configuration, IPv4/IPv6 mangle rules and boot ID. Preference readback does not certify attachment or Internet service in every mode; carrier availability determines the actual serving connection.

The signed package was installed on the connected box, with all 1,209 changed files verified. Authenticated Home-page tests selected LTE and returned to Auto through the actual queued worker, with matching readbacks and a mobile layout check. Existing configuration hashes and boot ID matched the pre-install snapshot. After reconnection, full vendor mangle-table hashes differed; the configured QManager TTL 64 and HL 64 hooks/rules, including ICMPv6 and HL-255 exclusions, were checked separately and remained present. Inseego OTA remained OFF.
