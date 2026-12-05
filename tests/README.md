# Verification

Run `ESIM_CGI_BASE=/path/to/verified-runtime/lib/cgi_base.sh python3 tests/test_esim.py` on Linux with jq and flock for isolated eSIM bridge tests. No real eSIM or activation code is used. See [RELEASE-21](../docs/RELEASE-21.md).

The same test now covers APN mode/read-back, roaming/data requests, Simbase RoamGuard opt-in, direct/proxy download routing, proxy failure, guided order, reboot-ID resume, failed-step retention and active-slot verification. Run `python3 build_workstation.py` followed by `python3 tests/test_workstation_proxy.py` for local CONNECT-tunnel and downloadable-kit checks. No Internet endpoint is contacted by these tests. See [RELEASE-22](../docs/RELEASE-22.md).

Run `python3 tests/test_nr_ca.py` on a system with jq. This replays sanitized NAS responses from speedtest phases and checks serving/neighbor separation, idle and handover behavior, malformed/unsupported data, strict NR CA signal records and absent metrics. It needs no modem or credentials.

The live update bridge was separately checked for session enforcement, same-origin POST enforcement, invalid-action rejection, signed-feed verification, duplicate-operation serialization, and completion across a web-service restart. See verification/release-20.json for the publication's actual result.

Firmware OTA URL control: `ESIM_CGI_BASE=/path/to/baseline/lib/cgi_base.sh python3 tests/test_firmware_ota.py` runs 16 isolated tests with fake mounts and vendor IPC. It verifies both carrier and fallback configurations, exact restoration, polling readback, boot mounting without IPC, busy-state refusal, unknown overrides, recovery, and CGI authorization. It never contacts an OTA server.

NR cache retention: run `python3 tests/test_nr_bwp_cache.py`, `python3 tests/test_nr_bwp_shell.py`, `python3 tests/test_nr_bwp.py` and `python3 tests/test_nr_ca.py` on Linux with jq. Tests exercise unchanged-report retention, changes in SIM/cell/frequencies/bandwidth, idle/reconnect, missing and malformed reports, monotonic/wall clock resets, query failures, validation expiry and real shell argument flow.

ZeroTier: `ESIM_CGI_BASE=/path/to/baseline/lib/cgi_base.sh python3 tests/test_zerotier.py` runs 16 isolated client/API/service/firewall tests without joining real networks. The source archive and bundled client hashes are also checked by `tests/test_package.py`.

Speedify GUI gateway: run `go test -mod=vendor ./...` and `go test -race -mod=vendor ./...` in `tools/speedify-web`. These check session/origin rejection, compressed and plain asset serving, traversal, managed connection hooks, unsupported settings, websocket forwarding and auth revocation. Vendor assets stay out of the source and signed package.

Password recovery: `python3 -m unittest discover -s tests -p test_password_recovery.py` runs isolated checks for the manual web-password helper; it never changes a router password.

Manual DNS/WARP/WireGuard: compile `tools/net-control` for the Linux host, then run `NET_CONTROL_TEST_BIN=/path/to/net-control python3 tests/test_network_vpn.py`. Provider tests use fake wgcf and never register with Cloudflare. `go test ./...` in the helper directory covers parsing, route plans, IPv6 bypass prevention, native firewall scoping and secret preservation. See [release 45](../docs/RELEASE-45.md) for hardware validation.

Updater prerequisites: `python3 tests/test_update_prerequisites.py` on Linux exercises missing stat with an absent or registered service, retained prerequisite during rollback, dependency checksum rejection, existing system-stat compatibility, symlink refusal, and ubus failure. No system service or utility is changed.
