# Verification

Run `ESIM_CGI_BASE=/path/to/verified-runtime/lib/cgi_base.sh python3 tests/test_esim.py` on Linux with jq and flock for isolated eSIM bridge tests. No real eSIM or activation code is used. See [RELEASE-21](../docs/RELEASE-21.md).

Run `python3 tests/test_nr_ca.py` on a system with jq. This replays sanitized NAS responses from speedtest phases and checks serving/neighbor separation, idle and handover behavior, malformed/unsupported data, strict NR CA signal records and absent metrics. It needs no modem or credentials.

The live update bridge was separately checked for session enforcement, same-origin POST enforcement, invalid-action rejection, signed-feed verification, duplicate-operation serialization, and completion across a web-service restart. See verification/release-20.json for the publication's actual result.
