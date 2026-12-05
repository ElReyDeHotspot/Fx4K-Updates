"""OEM CGI authorization, on-demand reads and private request lifecycle. No router writes."""
import json,os,subprocess,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
class OEMSettings(unittest.TestCase):
 def setUp(self):
  self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup);self.root=Path(self.temp.name)
  for p in ['lib','run','config']:(self.root/p).mkdir()
  for f in ['oem-settings-api.sh','oem-settings-worker.sh']:
   s=(BASE/'runtime'/f).read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"');(self.root/f).write_text(s)
  (self.root/'native.sh').write_text(f'QM_ROOT="{self.root}";QM_RUN="$QM_ROOT/run";export QM_ROOT QM_RUN\nPATH="$QM_ROOT:$PATH";export PATH\numask 077\nnative_identity_guard(){{ return 0; }}\n')
  (self.root/'lib/cgi_base.sh').write_text((BASE/'runtime/lib/cgi_base.sh').read_text().replace('/data/qmanager-inseego',str(self.root)))
  (self.root/'lib/cgi_auth.sh').write_text('require_auth(){ [ "${TEST_AUTH:-0}" = 1 ] && return 0;printf "Status: 401 Unauthorized\\n";cgi_headers;echo \'{"success":false}\';exit 0; }\n')
  (self.root/'dns-native.sh').write_text('nd_helper=$QM_ROOT/helper\nnd_capable(){ return 0; }\nnd_json(){ if [ -s "$1" ];then cat "$1";else echo \'{}\';fi; }\n')
  (self.root/'network.sh').write_text('net_spawn(){ printf "%s\\n" "$@" > "$QM_RUN/spawned"; }\n')
  self.exe('ubus','#!/bin/sh\necho "{}"\n')
  self.exe('helper','#!/bin/sh\necho "$1" >> "$QM_RUN/calls"\ncase "$1" in *-status) echo \'{"revision":"fixture"}\';;*-apply) cat > "$QM_RUN/captured";[ ! -f "$QM_RUN/reject" ] || { echo "OEM change failed" >&2;exit 1; };;esac\n')
 def exe(self,name,value):p=self.root/name;p.write_text(value);p.chmod(0o700)
 def api(self,body=None,auth=True,origin='http://router',query=''):
  raw=json.dumps(body) if body is not None else ''
  env={**os.environ,'TEST_AUTH':str(int(auth)),'REQUEST_METHOD':'POST' if body is not None else 'GET','HTTP_HOST':'router','HTTP_ORIGIN':origin,'CONTENT_LENGTH':str(len(raw)),'QUERY_STRING':query}
  r=subprocess.run(['sh',str(self.root/'oem-settings-api.sh'),'wifi'],input=raw,text=True,capture_output=True,env=env);self.assertEqual(r.returncode,0,r.stderr);return r.stdout
 def job(self):return json.loads((self.root/'run/oem-wifi-job.json').read_text())
 def worker(self):return subprocess.run(['sh',str(self.root/'oem-settings-worker.sh'),'wifi'],text=True,capture_output=True)
 def test_auth_and_origin(self):
  self.assertIn('401 Unauthorized',self.api(auth=False));self.assertIn('origin_rejected',self.api({'confirmed':True,'request':{}},origin='https://foreign.example'));self.assertFalse((self.root/'run/calls').exists())
 def test_get_and_job_are_read_only(self):
  self.assertIn('fixture',self.api());self.assertEqual((self.root/'run/calls').read_text(),'wifi-status\n');self.api(query='job=1');self.assertEqual((self.root/'run/calls').read_text(),'wifi-status\n');self.assertFalse((self.root/'run/spawned').exists())
 def test_secret_lifecycle(self):
  self.api({'confirmed':True,'request':{'password':'private-fixture'}});pending=self.root/'run/oem-wifi-pending.json';self.assertEqual(pending.stat().st_mode&0o777,0o600);self.assertNotIn('private-fixture',(self.root/'run/spawned').read_text());self.assertNotIn('private-fixture',json.dumps(self.job()));self.worker();self.assertEqual(self.job()['phase'],'complete');self.assertFalse(pending.exists());self.assertFalse((self.root/'run/oem-wifi-error').exists())
 def test_failure_cleans_secrets(self):
  self.api({'confirmed':True,'request':{'password':'private-fixture'}});(self.root/'run/reject').touch();self.worker();self.assertEqual(self.job()['phase'],'failed');self.assertNotIn('private-fixture',json.dumps(self.job()));self.assertFalse((self.root/'run/oem-wifi-pending.json').exists())
 def test_missing_confirmation(self):
  self.assertIn('Confirm',self.api({'request':{}}));self.assertFalse((self.root/'run/spawned').exists())
if __name__=='__main__':unittest.main()
