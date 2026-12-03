"""Reproducible compatibility patch for the owner-supplied, source-unavailable agent.
Changes only ParseActivationCode's nonempty-MatchingID branch. Never applies to
an unknown artifact. Authentication, TLS and profile installation are unchanged.
"""
from pathlib import Path
import argparse,hashlib
ORIGINAL_SHA256='831e0123f6e43feaaa36bd176a80c448eae5b5b9fd68fe0e36e73f7839edf38b'
OFFSET=0x2b7d00
BEFORE=bytes.fromhex('e60300b5') # CBNZ x6, 0x2c7d7c
AFTER=bytes.fromhex('1f000014') # B 0x2c7d7c
def patch(raw):
    if hashlib.sha256(raw).hexdigest()!=ORIGINAL_SHA256:raise ValueError('Unrecognized input agent SHA256')
    if raw[OFFSET:OFFSET+4]!=BEFORE:raise ValueError('Original branch does not match')
    return raw[:OFFSET]+AFTER+raw[OFFSET+4:]
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('original',type=Path);p.add_argument('output',type=Path);a=p.parse_args()
    result=patch(a.original.read_bytes());a.output.write_bytes(result)
    print(hashlib.sha256(result).hexdigest())
