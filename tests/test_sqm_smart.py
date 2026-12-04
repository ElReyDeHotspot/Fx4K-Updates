"""Bounded search, grade/speed selection, verified commit and transactional rollback."""
import json,os,subprocess,unittest
from pathlib import Path
import test_sqm as previous
BASE=previous.BASE
class Smart(unittest.TestCase):
 setUp=previous.SQM.setUp
 post=previous.SQM.post
 mutations=previous.SQM.mutations
 def setup_worker(self):
  for name in ['sqm-smart.sh','sqm-smart-policy.sh']:
   (self.root/name).write_text((BASE/'runtime'/name).read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"'))
  (self.root/'state').mkdir()
  self.original={'schema':1,'enabled':True,'boot':False,'device':'rmnet_data1','upload_kbps':2000,'download_kbps':10000}
  (self.root/'config/sqm.json').write_text(json.dumps(self.original));(self.root/'active').touch()
  (self.root/'run/sqm-smart-request.json').write_text('{"device":"rmnet_data1"}')
  with (self.root/'sqm-native.sh').open('a') as f:f.write('''
sqm_ready(){ [ -f "$QM_ROOT/active" ]; }
sqm_stop(){ echo stop >> "$QM_ROOT/mutations";rm -f "$QM_ROOT/active"; }
sqm_attach(){ echo "attach $*" >> "$QM_ROOT/mutations";touch "$QM_ROOT/active";jq -n --arg dev "$1" '{device:$dev}' > "$sqm_owned"; }
''')
  (self.root/'network.sh').write_text('net_spawn(){ [ "${FAIL_MONITOR:-0}" = 0 ] || return 1;echo spawn >> "$QM_ROOT/mutations"; }\n')
  (self.root/'probe.py').write_text('''import json,os,sys
from pathlib import Path
r=Path(os.environ['QM_ROOT']);run=Path(os.environ['QM_RUN']);p=r/'count';n=int(p.read_text())+1 if p.exists() else 1;p.write_text(str(n))
assert os.environ['QMI_SQM_INTERNAL']=='smart'
c=json.loads(Path(os.environ['QMI_SQM_CONFIG_FILE']).read_text())
if os.environ.get('CANCEL_AT')==str(n):(run/'sqm-smart-cancel').touch()
if os.environ.get('FAIL_AT')==str(n):
 (run/'sqm-test.json').write_text('{"status":"error","message":"Test service unavailable"}');sys.exit(1)
g='F' if not c['enabled'] else ('A+' if c['upload_kbps']<=6000 and c['download_kbps']<=60000 else 'C')
if os.environ.get('LUCKY_CURRENT') and c['enabled']:g='A+' if n==1 else 'A'
if os.environ.get('DEGRADE_FINAL') and n>=5:g='F'
v={'status':'complete','grade':g,'device':c['device'],'config':c,'worst_added_ms':3 if g=='A+' else (20 if g=='A' else 80),'download_added_ms':3 if g=='A+' else 80,'upload_added_ms':3 if g=='A+' else 80,'upload':{'mbps':10},'download':{'mbps':100}}
(run/'sqm-test.json').write_text(json.dumps(v))
''')
  (self.root/'probe.sh').write_text(f'#!/bin/sh\nexec python3 "{self.root}/probe.py"\n')
 def run_worker(self,**env):
  r=subprocess.run(['sh',str(self.root/'sqm-smart.sh')],env=os.environ|{'QMI_SQM_PROBE_BIN':str(self.root/'probe.sh')}|env,capture_output=True,text=True,timeout=10)
  return r,json.loads((self.root/'run/sqm-smart.json').read_text())
 def config(self):return json.loads((self.root/'config/sqm.json').read_text())
 def test_best_grade_then_fastest_profile_is_retested_and_saved(self):
  self.setup_worker();r,v=self.run_worker();self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(v['status'],'complete');self.assertEqual(v['probes'],5);self.assertEqual(v['verified']['grade'],'A+');self.assertEqual(self.config()['upload_kbps'],5500);self.assertEqual(self.config()['download_kbps'],55200);self.assertEqual(self.config()['mode'],'smart');self.assertFalse(self.config()['boot']);self.assertTrue((self.root/'state/sqm-smart-result.json').exists())
 def test_capacity_or_trial_failure_restores_previous_profile(self):
  for n in [2,3,5]:
   self.setup_worker();r,v=self.run_worker(FAIL_AT=str(n));self.assertNotEqual(r.returncode,0);self.assertEqual(v['status'],'error');self.assertEqual(self.config(),self.original);self.assertTrue((self.root/'active').exists());self.tear_down_worker()
 def tear_down_worker(self):
  # setUp creates a fresh root for subsequent subcases; no real network resources exist.
  self.tmp.cleanup();self.setUp()
 def test_cancel_restores_previous_profile(self):
  self.setup_worker();r,v=self.run_worker(CANCEL_AT='3');self.assertNotEqual(r.returncode,0);self.assertIn('cancelled',v['message']);self.assertEqual(self.config(),self.original);self.assertTrue((self.root/'active').exists())
 def test_worse_final_grade_is_never_committed(self):
  self.setup_worker();r,v=self.run_worker(DEGRADE_FINAL='1');self.assertNotEqual(r.returncode,0);self.assertIn('worse',v['message']);self.assertEqual(self.config(),self.original)
 def test_monitor_failure_rolls_back_even_after_config_write(self):
  self.setup_worker();r,v=self.run_worker(FAIL_MONITOR='1');self.assertNotEqual(r.returncode,0);self.assertEqual(self.config(),self.original);self.assertTrue((self.root/'active').exists())
 def test_other_wan_is_not_disrupted(self):
  self.setup_worker();self.original['device']='qmwan0';(self.root/'config/sqm.json').write_text(json.dumps(self.original));r,v=self.run_worker();self.assertNotEqual(r.returncode,0);self.assertEqual(self.config(),self.original);self.assertFalse((self.root/'count').exists())
 def test_lucky_current_a_plus_does_not_block_a_faster_repeatable_a(self):
  self.setup_worker();r,v=self.run_worker(LUCKY_CURRENT='1');self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(v['verified']['grade'],'A');self.assertEqual(v['probes'],6);self.assertEqual(self.config()['download_kbps'],85000);self.assertEqual(self.config()['upload_kbps'],8500)
 def api_tools(self):
  for name in ['iperf3','ping']:
   p=self.root/'bin'/name;p.write_text('#!/bin/sh\nexit 0\n');p.chmod(0o755)
 def test_smart_request_queues_work_without_changing_saved_rates(self):
  self.api_tools();v=self.post({'action':'smart','device':'rmnet_data1','confirmed':True});self.assertTrue(v['success']);self.assertEqual(self.mutations(),'spawn\n');self.assertFalse((self.root/'config/sqm.json').exists());self.assertTrue((self.root/'run/sqm-smart-request.json').exists())
 def test_cancel_is_allowed_while_worker_holds_network_lock(self):
  import fcntl
  with (self.root/'network.sh').open('a') as f:f.write('\nnet_running(){ [ "$1" = qmi-sqm-smart ]; }\n')
  with (self.root/'run/network-write.lock').open('w') as f:
   fcntl.flock(f,fcntl.LOCK_EX);v=self.post({'action':'smart_cancel','confirmed':True});self.assertTrue(v['success']);self.assertTrue((self.root/'run/sqm-smart-cancel').exists());self.assertEqual(self.mutations(),'')
 def test_start_failure_cannot_leave_a_permanent_running_indicator(self):
  self.api_tools()
  with (self.root/'network.sh').open('a') as f:f.write('\nnet_spawn(){ return 1; }\n')
  self.assertFalse(self.post({'action':'smart','device':'rmnet_data1','confirmed':True})['success']);self.assertEqual(json.loads((self.root/'run/sqm-smart.json').read_text())['status'],'error')
if __name__=='__main__':unittest.main()
