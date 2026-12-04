"""Cold boot: an empty native SIM response must still produce dashboard status."""
import json,os,subprocess,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
class EmptySIM(unittest.TestCase):
 def test_empty_successful_ubus_response_keeps_status_valid(self):
  with tempfile.TemporaryDirectory() as tmp:
   root=Path(tmp)
   for d in ['run','bin']:(root/d).mkdir()
   (root/'native.sh').write_text(f'QM_ROOT="{root}"\nQM_RUN="$QM_ROOT/run"\nPATH="$QM_ROOT/bin:$PATH";export PATH\nnative_fields(){{ echo \'{{}}\'; }}\nnative_band_list(){{ echo \'[]\'; }}\n')
   (root/'radio.sh').write_text('native_radio_snapshot(){ echo \'{"available":false,"diagnostics":{"provider":"unavailable"}}\'; }\n')
   for name in ['status.jq','radio-merge.jq']:(root/name).write_bytes((BASE/'runtime'/name).read_bytes())
   for name in ['ubus','ip']:
    p=root/'bin'/name;p.write_text('#!/bin/sh\nexit 0\n');p.chmod(0o755)
   r=subprocess.run(['sh',str(BASE/'runtime/poller.sh'),'--once'],env=os.environ|{'QM_ROOT':str(root)},capture_output=True,text=True,timeout=15)
   self.assertEqual(r.returncode,0,r.stderr);self.assertNotIn('invalid JSON',r.stderr);v=json.loads((root/'run/status.json').read_text());self.assertIsNone(v['network']['sim_slot']);self.assertFalse(v['modem_reachable'])
if __name__=='__main__':unittest.main()
