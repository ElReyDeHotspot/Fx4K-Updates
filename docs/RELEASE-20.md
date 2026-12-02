# CustomGUI 0.1.35+inseego.20-3

## Changes

NR CA now uses Qualcomm NAS Get ARFCN List `0x00D2`: TLV `0x1B` is NR RRC state, `0x1C` is serving frequencies, and `0x1D` is neighbors. The collector matches the primary RF and cell snapshots before reporting secondary serving ARFCNs. Inconsistent, malformed or unsupported replies remain unknown. The new read-only helper also supports NR CA signal getter `0x015C`, with a strict decoder for its optional carrier signal records.

The **Cellular Information** page has a live **Carrier aggregation** table. The **Software Update** page is enabled in the Inseego route guard and navigation, with check/install controls for the signed Fx4K feed. The backend enforces the existing CustomGUI session and same-origin POST checks. A separate procd worker continues while the web service restarts.

## Measurement limits

Multiple serving frequencies while RRC-connected establish the basis for `nr_ca_active`. This is not a per-carrier MAC scheduling measurement. `nr_carrier_aggregation.activity_basis` and `activation_detail_reported` expose that distinction. This firmware can refuse `0x015C` with QMI94; missing secondary band, PCI, width and signal values remain null. Aggregate bandwidth remains unknown if any carrier width is missing.

The earlier REA investigation verified the native DCI cache path and NAS getter in shipped modem libraries. A corrected DCI subscription and an NR BWP subscription received no usable carrier detail during the observed speedtests. These probes are not part of the deployed poller.

## Build integration

Against the full `.19` source:

1. Apply `gui/integration.patch`.
2. Copy `gui/customgui-update-card.tsx` to `components/system-settings/software-update/customgui-update-card.tsx`.
3. Copy `gui/inseego-carrier-info.tsx` to `components/inseego-carrier-info.tsx`.
4. Build with the project's existing locked dependencies: `node node_modules/next/dist/bin/next build --webpack`.
5. Run `build_runtime.py` with the exact `.19` baseline archive/manifest, `--overlay runtime`, the build's `out/` as `--web-root`, and `--fork 0.1.35-inseego.20`.
6. Run `build_feed.py` for that runtime with the `.19` predecessor and package revision3 plus the additional exact `.20-2` predecessor listed in the README, signing with the existing feed key outside this repository.

The predecessor remains `.19-1`; packages are immutable. Increment the runtime or package revision for subsequent publications and list their supported predecessor explicitly.

## Source references

- [Qualcomm NAS serving and neighbor ARFCN fields](https://github.com/aospa-op13/proprietary/blob/165e827303fd78898ad287e867c49561e84ed97c/qcril-qmi-services-headers/network_access_service_v01.h#L25033)
- [NR CA signal record schema](https://github.com/aospa-op13/proprietary/blob/165e827303fd78898ad287e867c49561e84ed97c/qcril-qmi-services-headers/network_access_service_v01.h#L30702)

See [UPDATING.md](UPDATING.md) for operator steps and recovery. Live verification for this publication is recorded in `verification/release-20.json`.

## Package revision 2

The first live installation test of revision1 exposed a nested opkg-lock conflict during the predecessor/version guard. Revision2 uses a numeric comparison for this feed's strict version format and performs the same monotonicity check at build time. The original `.20-1` artifact is retained for immutability and is withdrawn from the package index. The signed `.20-2` package upgrades the `.19-1` runtime, including boxes with `.20-1` unpacked after that failed attempt.

## Package revision 3

Changed web files receive their deployment timestamp after promotion. Reproducible archive entries have epoch mtimes, which previously allowed a browser's If-Modified-Since request to reuse a predecessor HTML/RSC page. Content hashes and package signature verification are unchanged. Revision3 uses the same runtime content as revision2, with this corrected installer, and accepts both the original `.19-1` baseline and the exact `.20-2` release. Its payload is cumulative against `.19`, so stale enrolled boxes can upgrade directly.

The refreshed standalone updater in `setup/fx4k-update` uses a fresh request identifier for every feed check. The checksum-pinned `setup/refresh-updater.sh` promotes it only after checking the enrolled key, firmware and current feed signature. The operator guide includes the verified refresh command. Enrollment now embeds the same fresh-request client.
