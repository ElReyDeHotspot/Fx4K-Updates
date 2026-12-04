"""Validate SQM request boundaries and queue ownership without changing networking."""
import json,os,subprocess,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
class SQM(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name)
  for d in ['bin','run','config','lib']:(self.root/d).mkdir()
  (self.root/'native.sh').write_text(f'QM_ROOT="{self.root}"\nQM_RUN="$QM_ROOT/run"\nexport QM_ROOT QM_RUN\nPATH="$QM_ROOT/bin:$PATH";export PATH\numask 077\nnative_identity_guard(){{ [ "${{BAD_DEVICE:-0}}" = 0 ]; }}\n')
  (self.root/'network.sh').write_text('net_running(){ return 1; }\nnet_spawn(){ echo spawn >> "$QM_ROOT/mutations"; }\nnet_stop(){ echo stop >> "$QM_ROOT/mutations"; }\n')
  (self.root/'sqm-native.sh').write_text((BASE/'runtime/sqm-native.sh').read_text()+'''
sqm_capable(){ return 0; }
sqm_stop(){ echo cleanup >> "$QM_ROOT/mutations"; }
sqm_attach(){ echo "attach $*" >> "$QM_ROOT/mutations";[ "${ATTACH_FAIL:-0}" = 0 ]; }
sqm_status(){ jq -n --argjson config "$(sqm_read_config)" '{success:true,config:$config}'; }
''')
  (self.root/'api.sh').write_text((BASE/'runtime/sqm-api.sh').read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"'))
  (self.root/'lib/cgi_base.sh').write_text(Path(os.environ['ESIM_CGI_BASE']).read_text().replace('/data/qmanager-inseego',str(self.root)))
  (self.root/'lib/cgi_auth.sh').write_text('require_auth(){ [ "${TEST_AUTH:-0}" = 1 ] && return 0;echo \'{"success":false}\';exit 0; }\n')
 def config(self,**kw):return dict(schema=1,enabled=True,boot=False,device='rmnet_data1',upload_kbps=5000,download_kbps=10000,**kw)
 def post(self,body,**env):
  raw=json.dumps(body);r=subprocess.run(['sh',str(self.root/'api.sh')],input=raw,text=True,capture_output=True,timeout=10,env=os.environ|{'REQUEST_METHOD':'POST','CONTENT_TYPE':'application/json','CONTENT_LENGTH':str(len(raw)),'HTTP_HOST':'192.168.1.1','HTTP_ORIGIN':'http://192.168.1.1','TEST_AUTH':'1'}|env)
  self.assertIn('{',r.stdout,r.stderr);return json.loads(r.stdout[r.stdout.index('{'):])
 def payload(self):return self.config()|{'action':'apply','confirmed':True}
 def mutations(self):return (self.root/'mutations').read_text() if (self.root/'mutations').exists() else ''
 def test_authentication_and_origin(self):
  for env in [{'TEST_AUTH':'0'},{'HTTP_ORIGIN':'http://evil.example'}]:self.assertFalse(self.post(self.payload(),**env)['success']);self.assertEqual(self.mutations(),'')
 def test_confirmation_and_device_guard(self):
  self.assertFalse(self.post(self.payload()|{'confirmed':False})['success']);self.assertFalse(self.post(self.payload(),BAD_DEVICE='1')['success']);self.assertEqual(self.mutations(),'')
 def test_rejects_invalid_rates_and_names_before_mutation(self):
  for v in [0,99,2500001,5.5,'5000',None]:self.assertFalse(self.post(self.payload()|{'upload_kbps':v})['success'])
  for v in ['lo','eth0','rmnet_data1;touch /tmp/x','../../x','rmnet_data111','qmwan0\n']:
   self.assertFalse(self.post(self.payload()|{'device':v})['success'])
  self.assertEqual(self.mutations(),'')
 def test_apply_saves_only_after_attachment(self):
  v=self.post(self.payload());self.assertTrue(v['success']);self.assertEqual(v['config'],self.config());self.assertIn('attach rmnet_data1 5000 10000',self.mutations());self.assertIn('spawn',self.mutations())
 def test_failure_preserves_previous_config(self):
  old=self.config()|{'enabled':False};(self.root/'config/sqm.json').write_text(json.dumps(old));self.assertFalse(self.post(self.payload(),ATTACH_FAIL='1')['success']);self.assertEqual(json.loads((self.root/'config/sqm.json').read_text()),old)
 def test_disable_removes_startup_preference(self):
  (self.root/'config/sqm.json').write_text(json.dumps(self.config()|{'boot':True}));v=self.post({'action':'disable','confirmed':True});self.assertTrue(v['success']);self.assertFalse(v['config']['enabled']);self.assertFalse(v['config']['boot']);self.assertNotIn('attach',self.mutations())
 def test_invalid_config_cannot_be_used_to_choose_an_interface(self):
  (self.root/'config/sqm.json').write_text(json.dumps(self.config()|{'device':'lo'}));self.assertFalse(self.post(self.payload())['success']);self.assertEqual(self.mutations(),'')
 def test_deployment_lock_prevents_changes(self):
  import fcntl
  with (self.root/'run/deploy.lock').open('w') as f:
   fcntl.flock(f,fcntl.LOCK_EX);self.assertFalse(self.post(self.payload())['success']);self.assertEqual(self.mutations(),'')
 def worker_fixture(self):
  (self.root/'worker.sh').write_text((BASE/'runtime/sqm-test.sh').read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"'))
  (self.root/'run/sqm-test-request.json').write_text('{"device":"rmnet_data1"}')
  for name,code in {
   'ip':'#!/bin/sh\necho \'[{"flags":["UP"]}]\'\n',
   'ping':'''#!/usr/bin/env python3
import os,json
from pathlib import Path
s=json.loads((Path(os.environ['QM_RUN'])/'sqm-test.json').read_text());added=0 if s['phase']=='idle' else int(os.environ.get('ADDED_DELAY','15'))
for n in range(25):print(f'64 bytes from 1.1.1.1: seq={n} ttl=64 time={50+added} ms')
sent=100 if os.environ.get('HIGH_LOSS') else 25
print(f'{sent} packets transmitted, 25 packets received, 0% packet loss')
''',
   'iperf3':'''#!/usr/bin/env python3
import os,json,time
time.sleep(.1)
if os.environ.get('LOAD_FAIL'):print(json.dumps({'error':'No test service'}))
else:print(json.dumps({'end':{'sum_received':{'bytes':10000000,'seconds':2 if os.environ.get('SHORT_LOAD') else 8,'bits_per_second':10000000}}}))
'''
  }.items():
   p=self.root/'bin'/name;p.write_text(code);p.chmod(0o755)
 def run_worker(self,**env):
  self.worker_fixture();r=subprocess.run(['sh',str(self.root/'worker.sh')],env=os.environ|env,text=True,capture_output=True,timeout=10)
  return r,json.loads((self.root/'run/sqm-test.json').read_text())
 def test_bufferbloat_grade_and_before_snapshot(self):
  r,v=self.run_worker();self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(v['grade'],'A');self.assertEqual(v['worst_added_ms'],15);self.assertTrue((self.root/'run/sqm-test-before.json').exists());self.assertEqual(self.mutations(),'')
 def test_short_or_lossy_load_cannot_receive_a_grade(self):
  for env in [{'SHORT_LOAD':'1'},{'HIGH_LOSS':'1'}]:
   r,v=self.run_worker(**env);self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(v['status'],'incomplete');self.assertIsNone(v['grade'])
 def test_failed_load_never_reports_success(self):
  r,v=self.run_worker(LOAD_FAIL='1');self.assertNotEqual(r.returncode,0);self.assertEqual(v['status'],'error');self.assertNotIn('grade',v)
 def test_test_action_does_not_change_shaping_settings(self):
  self.worker_fixture();v=self.post({"action":"test","confirmed":True,"device":"rmnet_data1"});self.assertTrue(v["success"]);self.assertEqual(self.mutations(),"spawn\n");self.assertFalse((self.root/"config/sqm.json").exists())
 def test_other_wan_queues_do_not_make_a_test_an_after_result(self):
  with (self.root/"sqm-native.sh").open("a") as f:f.write("\nsqm_ready(){ return 0; }\n")
  (self.root/"run/sqm-owned.json").write_text('{"device":"qmwan0"}')
  r,v=self.run_worker();self.assertEqual(r.returncode,0,r.stderr);self.assertFalse(v["sqm_active"]);self.assertTrue((self.root/"run/sqm-test-before.json").exists())
 def test_high_delay_is_reported_as_f(self):
  r,v=self.run_worker(ADDED_DELAY='500');self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(v['grade'],'F')
if __name__=='__main__':unittest.main()
