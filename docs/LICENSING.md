# Chester Tech customer and third-party notice

These FX4200/FX4210 update packages and Chester Tech-specific integrations are intended for authorized Chester Tech customers using supported, enrolled devices.

Includes QManager by DrDolomite; third-party components retain their respective licenses.

This customer-use notice does not replace or restrict rights granted by upstream or third-party licenses. It does not claim ownership of third-party software.

## QManager

QManager is by DrDolomite. Its full MIT License with Commons Clause and original copyright notice are preserved in [LICENSE-UPSTREAM](../LICENSE-UPSTREAM) and in every published IPK's notice bundle.

## GNU stat

`stat` reads file metadata, including ownership, permissions, size and file identity. QManager uses these results for startup and file safety checks. It does not read or transmit the contents of those files.

The distributed executable is GNU coreutils `stat` 9.3, packaged by OpenWrt as `9.3-1`. It remains under **GPL-3.0-or-later**. Its [full license](../third_party/coreutils-COPYING.GPL-3.0) is included in every published IPK.

[Download the GNU/OpenWrt corresponding-source and build-materials archive](../third_party/coreutils-stat-9.3-1-corresponding-source.tar.gz).

The source archive covers the third-party GNU/OpenWrt components identified in its manifest. Chester Tech application development sources are maintained separately and are not included in that archive.

## Other third-party components

The IPKs also preserve the applicable notices for musl, Tailscale, zapret, ZeroTier, the SSH terminal libraries and other bundled components. Optional VPN downloads retain their own notices. The matching [ZeroTier source](../third_party/zerotier-1.16.2-source.tar.gz) remains available separately.

## Notices supplied with the updates

Each public IPK contains the customer notice, the full QManager upstream license and component-specific notices. The GNU license and source-location notice are included alongside them. After installation, these notices are available under `/data/.fx4k-updates/licenses/`.

The package notice revisions preserve the application runtime and GNU executable bytes. Signed update verification remains required.

The public package revisions are **50-5, 49-4 and 48-3**. Their checksums and the GNU source archive checksum are covered by the separately signed [release catalog](../feed/RELEASES.json). The normal signed package feed continues to select only the latest release, **50-5**.

The IPK archive layers use USTAR and include explicit notice-directory entries for compatibility with the router's opkg extractor. All 37 installed notice files were hash-verified on the connected FX4210.
