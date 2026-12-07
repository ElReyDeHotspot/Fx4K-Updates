# Manual DNS, WARP and WireGuard — 0.1.35+inseego.45-2

## Manual DNS

Open **Local Network → Manual DNS**. Choose Carrier / automatic, Cloudflare, Google, Quad9, Cloudflare malware/family filtering, or manual IPv4/IPv6 addresses. Presets show both address families. **Test DNS** queries example.com from the router through each resolver; **Apply DNS** saves and applies the selection.

Optional LAN redirection covers UDP/TCP port 53, including IPv6 clients using carrier-advertised DNS. It does not intercept encrypted DNS. The Live Traffic website block list keeps its separate dnsmasq configuration. Carrier mode restores the native resolver link and removes the redirects. Existing deployments retain carrier DNS until a selection is applied.

An active client profile can temporarily supply DNS. Its DNS requests bind to the tunnel source address, and the saved Manual DNS selection resumes when that client stops. DNS addresses must be covered by the peer's allowed networks and have a matching tunnel address family.

## Optional WARP / WireGuard tools

Open **Monitoring → WARP / WireGuard**, also linked from Manual DNS. **Install VPN tools** downloads a checksum-pinned userspace WireGuard engine and wgcf. Installation creates no Cloudflare account and starts no tunnel. The native kernel advertises WireGuard as a module but does not ship the matching signed module, so this implementation uses TUN and wireguard-go.

WARP is a community integration using [wgcf](https://github.com/ViRb3/wgcf), not the official Cloudflare Linux daemon. Register free WARP only after reviewing and accepting [Cloudflare's consumer terms](https://www.cloudflare.com/application/terms/). Apply an existing WARP+ license to that account, or import an existing WARP/WARP+ WireGuard profile. Account/license operations require a working Internet connection. They do not create a paid entitlement.

Start the profile and select **Verify WARP / WARP+**. The page reports WARP+ only when a tunneled HTTPS Cloudflare trace returns `warp=plus`; a stored license is not proof of entitlement. Live Cloudflare registration and paid-license verification were not performed. Their adapter, validation and secret handling were tested with an isolated fake provider.

## WireGuard client and server

- Import standard WireGuard configurations with IPv4/IPv6 addresses, DNS, MTU, keys, peers, allowed networks, endpoints and keepalives. Executable hooks and custom tables/fwmarks are rejected.
- Choose LAN routing, router-and-LAN routing, or specific allowed networks. One client can run at a time; stop an active Speedify connection first. Local management, Tailscale and ZeroTier routes are preserved.
- An IPv4-only default tunnel blocks LAN IPv6 Internet bypass. The optional LAN kill switch stays enforced while an enabled tunnel is unavailable; intentionally stopping the profile removes it.
- Create a server with generated keys, add generated or existing client peers, and download client configurations. Configure the public endpoint before exporting a generated client. Server LAN access, Internet sharing and router management permissions are independent settings.
- An inbound server needs a reachable UDP endpoint. Carrier CGNAT can prevent direct inbound access. Choose a distinct port and tunnel subnet for each active server.
- Saved profiles can start on boot. Startup retries through busy locks/readiness failures; manual Stop cancels pending startup while retaining the saved boot preference. Settings are saved privately and durably.
- Normal status includes public keys, addresses, handshakes and byte counters. Private keys, preshared keys and WARP credentials are excluded. Explicit authenticated exports contain private keys and must be stored securely.

## Router integration and validation

Tested on the connected FX4210 / 2.27.1 SVN 7:

- Manual DNS queries, apply, IPv4/IPv6 LAN redirects, router resolution/HTTPS, idempotent reconciliation and restoration to carrier DNS.
- Real userspace WireGuard client/server handshakes and transferred bytes over IPv4 and IPv6.
- Server IPv4 and IPv6 Internet sharing, simulated LAN client forwarding/NAT in both families, tunnel-bound DNS in both families, default-client routing, IPv6 bypass protection and clean Stop.
- Reconciliation retains handshakes. The route cache ignores asynchronous vendor copies of managed main-table routes into cellular tables.
- Native firewall4 forwarding and return-path rules are scoped to the managed VPN. IPv4/IPv6 iptables mangle rules, TTL/HL settings and packet/connection marks are not rewritten. Owned rules are removed without flushing unrelated chains.
- 18 Go tests; 12 isolated DNS/VPN auth, recovery, secret lifecycle and startup tests; 25 ZeroTier regression tests; production static web build and browser checks at desktop/mobile sizes.

Pinned optional sources: wireguard-go `b3bc704ef0ee21a36298601a9e1e5ff90377ac52`, wgcf `de6bba7147dc965a1b8e4de113a709750697ccea`. The archive includes their MIT licenses. Its SHA-256 and executable hashes are embedded in the signed QManager runtime. The QManager feed remains a single-package feed.

No VPN, DNS override, WARP account or server is enabled by default. This release retains the existing Inseego firmware OTA OFF default and the separate QManager software-update controls.

The signed 45-2 package was installed and all 1,151 changed files were verified. The actual GitHub optional download verified in 4.45 seconds. Authenticated API and live desktop/mobile browser checks passed. Test profiles were removed, carrier DNS was restored, OTA remained OFF and the router did not reboot. Approximately 483 MiB remained free on /data after temporary test cleanup.
