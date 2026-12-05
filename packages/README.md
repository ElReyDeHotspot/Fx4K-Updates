# Optional VPN tools

`wireguard-tools-arm64-1.tar.gz` contains static Linux ARM64 builds of:

- [wireguard-go](https://github.com/WireGuard/wireguard-go/tree/b3bc704ef0ee21a36298601a9e1e5ff90377ac52), commit `b3bc704ef0ee21a36298601a9e1e5ff90377ac52`.
- [wgcf](https://github.com/ViRb3/wgcf/tree/de6bba7147dc965a1b8e4de113a709750697ccea), commit `de6bba7147dc965a1b8e4de113a709750697ccea`.

Both MIT license files are included in `licenses/`. Built with Go 1.27.4 using `GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go build -buildvcs=false -trimpath -ldflags='-s -w'` from each pinned source tree. Go module checksum verification remains enabled.

Archive SHA-256: `23dab155c7d85a31cc03a19a2fe24c9b18eaefb55fdbbf18cb6c3c17234a24f3`.

QManager embeds the archive and executable hashes in its signed runtime metadata and verifies them before use. This archive is an optional application download, not an extra entry in the QManager opkg feed. It contains no credentials or account registration. Install/start and Cloudflare account actions are separate user choices.
