"""Run the real shell provider with simulated QRTR responses and SIM identity."""
import hashlib,json,os,shutil,subprocess,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]

class ProviderIntegration(unittest.TestCase):
 def test_sim_identity_survives_endpoint_argument_parsing(self):
  with tempfile.TemporaryDirectory() as folder:
   root=Path(folder);(root/'bin').mkdir();(root/'run').mkdir()
   for name in ['radio.sh','nas-decode.jq','nr-bwp-cache.jq','nr-bwp-merge.jq']:
    shutil.copyfile(ROOT/'runtime'/name,root/name)
   shutil.copyfile(ROOT/'tests/fixtures/nas-enums.json',root/'nas-enums.json')
   sample=next(json.loads(line) for line in (ROOT/'tests/fixtures/speedtest-nr-live.ndjson').read_text(encoding='utf-8-sig').splitlines() if json.loads(line).get('test',{}).get('phase')=='download')
   for query in ['rf','cell','signal','ca']:
    shutil.copyfile(ROOT/'tests/fixtures'/('nas-'+query+'.json'),root/('nas-'+query+'.json'))
   for query,key in [('arfcn','arfcn'),('nr-ca','nr_ca')]:
    (root/('nas-'+query+'.json')).write_text(json.dumps(sample[key]))
   (root/'native.sh').write_text('QM_RUN=$QM_ROOT/run\nexport PATH="$QM_ROOT/bin:/usr/bin:/bin"\numask 077\n')
   helper=root/'bin/qmi-read';helper.write_text('#!/bin/sh\n[ "$2:$3" = 3:140 ] || exit 2\ncat "$QM_ROOT/nas-$1.json"\n');helper.chmod(0o700)
   (root/'qmi-read.json').write_text(json.dumps({'sha256':hashlib.sha256(helper.read_bytes()).hexdigest()}))
   lookup=root/'bin/qrtr-lookup';lookup.write_text('#!/bin/sh\nprintf "3 1 0 3 140\\n"\n');lookup.chmod(0o700)
   env=os.environ|{'QM_ROOT':str(root)}
   cmd='. "$QM_ROOT/radio.sh"; native_radio_snapshot 2 \'{"iccid":"test-profile"}\''
   result=json.loads(subprocess.check_output(['/bin/sh','-c',cmd],env=env))
   self.assertTrue(result['available'])
   state=json.loads((root/'run/nr-bwp-context.json').read_text())
   self.assertEqual(state['context']['identity'],{'slot':2,'iccid':'test-profile'})

if __name__=='__main__':unittest.main()
