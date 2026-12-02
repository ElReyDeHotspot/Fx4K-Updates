# Verification

Run `python3 tests/test_nr_ca.py` on a system with jq. This replays sanitized NAS responses from speedtest phases and checks serving/neighbor separation, idle and handover behavior, malformed/unsupported data, strict NR CA signal records and absent metrics. It needs no modem or credentials.

The live update bridge was separately checked for session enforcement, same-origin POST enforcement, invalid-action rejection, signed-feed verification, duplicate-operation serialization, and completion across a web-service restart. See verification/release-20.json for the publication's actual result.
