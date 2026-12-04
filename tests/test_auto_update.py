"""Automatic signed software updates: opt-in, scheduling, trust and firmware separation."""
import json,os,subprocess,tempfile,time,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
class AutoUpdate(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name)
  for d in ['bin','lib','config','state','run']:(self.root/d).mkdir()
  (self.root/'native.sh').write_text(f'QM_ROOT="{self.root}"\nQM_RUN="$QM_ROOT/run"\nPATH="$QM_ROOT/bin:$PATH";export QM_ROOT QM_RUN PATH\numask 077\nnative_identity_guard(){{ [ "${{BAD_DEVICE:-0}}" = 0 ]; }}\n')
  for name in ['fx4k-update-native.sh','fx4k-update-worker.sh','fx4k-update-api.sh','fx4k-auto-monitor.sh']:
   s=(BASE/'runtime'/name).read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"').replace('fx4k_client=/data/.fx4k-updates/fx4k-update',f'fx4k_client="{self.root}/client"')
   (self.root/name).write_text(s)
  (self.root/'network.sh').write_text('net_spawn(){ echo "$1 $2" >> "$QM_ROOT/spawned"; }\n')
  (self.root/'firmware-ota-native.sh').write_text('ota_idle(){ [ "${FW_BUSY:-0}" = 0 ]; }\n')
  (self.root/'lib/cgi_base.sh').write_text(Path(os.environ['ESIM_CGI_BASE']).read_text().replace('/data/qmanager-inseego',str(self.root)))
  (self.root/'lib/cgi_auth.sh').write_text("require_auth(){ [ \"${TEST_AUTH:-0}\" = 1 ] && return 0;echo '{\"success\":false}';exit 0; }\n")
  self.exe('bin/ubus',"#!/bin/sh\necho \"$*\" >> \"$QM_ROOT/ubus-calls\"\necho '{}'\n")
  self.exe('client',r'''#!/usr/bin/env python3
import json,os,sys
from pathlib import Path
r=Path(os.environ['QM_ROOT']);a=sys.argv[1:]
with (r/'client-calls').open('a') as f:f.write(' '.join(a)+'\n')
if a==['--check']:
 if os.environ.get('FAIL_CHECK')=='1':sys.exit(1)
 print('Feed signature verified. Published package: '+os.environ.get('PUBLISHED','0.1.35+inseego.43-1')+'.')
 if os.environ.get('DISABLE_AFTER_CHECK')=='1':(r/'config/fx4k-auto-update.json').write_text('{"schema":1,"enabled":false,"interval_hours":24}')
elif a!=['--upgrade']:sys.exit(2)
''')
  (self.root/'state/fx4k-release').write_text('0.1.35+inseego.42-1 fixturehash\n')
 def exe(self,name,code):p=self.root/name;p.write_text(code);p.chmod(0o755)
 def env(self,**extra):return os.environ|{'QM_ROOT':str(self.root),'QM_RUN':str(self.root/'run'),'PATH':str(self.root/'bin')+':'+os.environ['PATH']}|extra
 def enabled(self,at=0,hours=24):
  (self.root/'config/fx4k-auto-update.json').write_text(json.dumps({'schema':1,'enabled':True,'interval_hours':hours,'enabled_at':at}))
 def shell(self,code):return subprocess.run(['sh','-c',f'. "{self.root}/native.sh";. "$QM_ROOT/fx4k-update-native.sh";'+code],env=self.env(),capture_output=True,text=True,timeout=15)
 def worker(self,**extra):return subprocess.run(['sh',str(self.root/'fx4k-update-worker.sh'),'auto'],env=self.env(**extra),capture_output=True,text=True,timeout=15)
 def calls(self):return (self.root/'client-calls').read_text() if (self.root/'client-calls').exists() else ''
 def post(self,body,**extra):
  raw=json.dumps(body);env=self.env(REQUEST_METHOD='POST',CONTENT_TYPE='application/json',CONTENT_LENGTH=str(len(raw)),HTTP_HOST='router',HTTP_ORIGIN='http://router',TEST_AUTH='1')|extra
  r=subprocess.run(['sh',str(self.root/'fx4k-update-api.sh')],input=raw,env=env,capture_output=True,text=True,timeout=15);self.assertIn('{',r.stdout,r.stderr);return json.loads(r.stdout[r.stdout.index('{'):])
 def test_disabled_by_default_without_any_network_request(self):
  self.assertEqual(self.worker().returncode,0);self.assertEqual(self.calls(),'')
  r=self.shell('fx4k_status');self.assertEqual(r.returncode,0,r.stderr);self.assertFalse(json.loads(r.stdout)['auto_update']['enabled'])
 def test_enable_requires_auth_origin_confirmation_and_boolean(self):
  for extra,body in [({'TEST_AUTH':'0'},{'confirmed':True,'enabled':True}),({'HTTP_ORIGIN':'http://other.invalid'},{'confirmed':True,'enabled':True}),({}, {'enabled':True}),({}, {'confirmed':True,'enabled':'yes'}),({'BAD_DEVICE':'1'},{'confirmed':True,'enabled':True})]:
   self.assertFalse(self.post({'action':'auto','interval_hours':24}|body,**extra)['success'])
  self.assertFalse((self.root/'config/fx4k-auto-update.json').exists());self.assertEqual(self.calls(),'')
 def test_frequency_whitelist_and_persistent_preference(self):
  self.assertFalse(self.post({'action':'auto','confirmed':True,'enabled':True,'interval_hours':1})['success'])
  self.assertTrue(self.post({'action':'auto','confirmed':True,'enabled':True,'interval_hours':72})['success'])
  v=json.loads((self.root/'config/fx4k-auto-update.json').read_text());self.assertEqual(v['interval_hours'],72);self.assertTrue(v['enabled']);self.assertEqual(self.calls(),'')
 def test_schedule_startup_enable_delay_interval_and_clock_recovery(self):
  self.enabled(at=1000)
  for now,uptime,want in [(1200,1000,False),(1500,100,False),(1500,1000,True)]:self.assertEqual(self.shell(f'fx4k_auto_due {now} {uptime}').returncode==0,want)
  (self.root/'state/fx4k-auto-update.json').write_text('{"last_attempt":1500,"next_attempt":87900}')
  self.assertNotEqual(self.shell('fx4k_auto_due 2000 1000').returncode,0);self.assertEqual(self.shell('fx4k_auto_due 87900 1000').returncode,0)
  self.assertEqual(self.shell('fx4k_auto_due 500 1000').returncode,0)
 def test_newer_signed_release_uses_existing_upgrade_client(self):
  self.enabled();r=self.worker();self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(self.calls(),'--check\n--upgrade\n');self.assertEqual(json.loads((self.root/'run/fx4k-update-status.json').read_text())['phase'],'complete')
 def test_equal_older_or_bad_feed_never_installs(self):
  self.enabled()
  for version in ['0.1.35+inseego.42-1','0.1.35+inseego.41-1','invalid']:
   (self.root/'client-calls').write_text('');r=self.worker(PUBLISHED=version);self.assertNotIn('--upgrade',self.calls())
 def test_signature_or_network_failure_backs_off_one_hour(self):
  self.enabled();self.assertNotEqual(self.worker(FAIL_CHECK='1').returncode,0);self.assertNotIn('--upgrade',self.calls());v=json.loads((self.root/'state/fx4k-auto-update.json').read_text());self.assertEqual(v['next_attempt']-v['last_attempt'],3600);self.assertEqual(v['result'],'failed')
 def test_disable_during_check_prevents_installation(self):
  self.enabled();r=self.worker(DISABLE_AFTER_CHECK='1');self.assertEqual(r.returncode,0,r.stderr);self.assertNotIn('--upgrade',self.calls())
 def test_busy_inseego_firmware_defers_without_modifying_ota(self):
  self.enabled();p=self.root/'config/firmware-ota.json';p.write_text('{"desired_block":true}');r=self.worker(FW_BUSY='1');self.assertEqual(r.returncode,0,r.stderr);self.assertNotIn('--upgrade',self.calls());self.assertEqual(p.read_text(),'{"desired_block":true}');self.assertEqual(json.loads((self.root/'state/fx4k-auto-update.json').read_text())['result'],'deferred')
 def test_disabling_stops_only_monitor_and_preserves_running_job(self):
  self.enabled();(self.root/'run/fx4k-update-status.json').write_text('{"phase":"installing","updated_at":0}')
  self.assertTrue(self.post({'action':'auto','confirmed':True,'enabled':False,'interval_hours':24})['success']);calls=(self.root/'ubus-calls').read_text();self.assertIn('qmi-fx4k-auto',calls);self.assertNotIn('service delete {"name":"qmi-fx4k-update"}',calls)
 def test_empty_status_is_valid_json(self):
  (self.root/'run/fx4k-update-status.json').write_text('');r=self.shell('fx4k_status');self.assertEqual(r.returncode,0,r.stderr);self.assertTrue(json.loads(r.stdout)['success'])
if __name__=='__main__':unittest.main()
