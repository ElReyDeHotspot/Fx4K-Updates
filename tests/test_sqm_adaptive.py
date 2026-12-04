"""Independent direction control, recovery, bounds and missing-feedback safeguards."""
import json,os,subprocess,unittest
from pathlib import Path
import test_sqm as previous
BASE=previous.BASE
A={'min_upload_kbps':500,'base_upload_kbps':3000,'max_upload_kbps':6000,'min_download_kbps':20000,'base_download_kbps':100000,'max_download_kbps':150000,'target_ms':10}
class Adaptive(unittest.TestCase):
 def step(self,old=None,up=0,down=0,rtt=(50,60),**kw):
  d={'cfg':{'device':'rmnet_data1','adaptive':A},'previous':old,'now':(old['now']+2 if old else 2),'ifindex':2,
    'rx':(old['rx'] if old else 0)+down*250,'tx':(old['tx'] if old else 0)+up*250,
    'qup':(old['qup'] if old else 0)+(up*200),'qdown':(old['qdown'] if old else 0)+(down*200),'rtt':list(rtt)}|kw
  r=subprocess.run(['jq','-f',str(BASE/'runtime/sqm-adaptive-policy.jq')],input=json.dumps(d),capture_output=True,text=True,check=True);return json.loads(r.stdout)
 def warm(self):
  v=None
  for _ in range(4):v=self.step(v)
  return v
 def test_upload_congestion_does_not_cut_download(self):
  v=self.warm()
  for _ in range(3):v=self.step(v,up=2800,rtt=(80,90))
  self.assertLess(v['upload_kbps'],3000);self.assertEqual(v['download_kbps'],100000)
 def test_download_congestion_does_not_cut_upload(self):
  v=self.warm()
  for _ in range(3):v=self.step(v,down=90000,rtt=(80,90))
  self.assertLess(v['download_kbps'],100000);self.assertEqual(v['upload_kbps'],3000)
 def test_rate_recovers_when_capacity_returns(self):
  v=self.warm()
  for _ in range(3):v=self.step(v,down=90000,rtt=(100,110))
  low=v['download_kbps']
  for _ in range(8):v=self.step(v,down=v['download_kbps']*.9)
  self.assertGreater(v['download_kbps'],low)
 def test_missing_probes_never_cut_or_raise_limits(self):
  v=self.warm();before=(v['upload_kbps'],v['download_kbps'])
  for _ in range(10):v=self.step(v,up=3000,down=100000,rtt=(None,None))
  self.assertEqual((v['upload_kbps'],v['download_kbps']),before);self.assertEqual(v['status'],'no-probes')
 def test_single_reflector_spike_is_not_shared_congestion(self):
  v=self.warm()
  for _ in range(10):v=self.step(v,up=2000,down=70000,rtt=(150,60))
  self.assertEqual(v['download_kbps'],100000);self.assertEqual(v['upload_kbps'],3000)
 def test_floor_prevents_collapse_and_is_reported(self):
  v=self.warm()
  for _ in range(20):v=self.step(v,down=15000,rtt=(150,160))
  self.assertEqual(v['download_kbps'],20000);self.assertEqual(v['status'],'floor-reached')
 def test_idle_recovers_baseline_not_maximum(self):
  v=self.warm();v['download_kbps']=25000
  for _ in range(20):v=self.step(v)
  self.assertEqual(v['download_kbps'],100000)
 def test_queue_bypass_holds_rates_instead_of_collapsing(self):
  v=self.warm();v=self.step(v,down=90000,rtt=(150,160),qdown=v['qdown']);self.assertEqual(v['status'],'queue-bypass');self.assertEqual(v['download_kbps'],100000)
 def test_interface_recreation_resets_to_baseline(self):
  v=self.warm();v['download_kbps']=25000;v=self.step(v,ifindex=9);self.assertEqual(v['download_kbps'],100000);self.assertEqual(v['status'],'learning')
class AdaptiveAPI(unittest.TestCase):
 setUp=previous.SQM.setUp
 post=previous.SQM.post
 mutations=previous.SQM.mutations
 def install(self):
  p=self.root/'sqm-native.sh'
  with p.open('a') as f:f.write(f'\n. "{self.root}/sqm-adaptive.sh"\n')
  (self.root/'sqm-adaptive.sh').write_text((BASE/'runtime/sqm-adaptive.sh').read_text()+'\nsqm_adaptive_start_worker(){ echo adaptive_spawn >> "$QM_ROOT/mutations"; }\n')
 def body(self):return {'action':'adaptive_start','confirmed':True,'boot':False,'device':'rmnet_data1','adaptive':A}
 def test_authenticated_start_saves_validated_bounds(self):
  self.install();v=self.post(self.body());self.assertTrue(v['success']);self.assertEqual(v['config']['mode'],'adaptive');self.assertEqual(v['config']['download_kbps'],100000)
 def test_invalid_bounds_rejected_before_queue_changes(self):
  self.install()
  for patch in [{'min_download_kbps':120000},{'target_ms':0},{'max_upload_kbps':3000000}]:
   self.assertFalse(self.post(self.body()|{'adaptive':A|patch})['success'])
  self.assertEqual(self.mutations(),'')
 def test_cellular_auto_follow_uses_active_route(self):
  self.install()
  code='. "'+str(self.root)+'/sqm-adaptive.sh";sqm_device_valid(){ return 0; };'
  code += '''ip(){ case "$*" in *route*) echo '[{"dst":"default","dev":"rmnet_data0"}]';;*link*) echo '[{"flags":["UP"]}]';;esac; };
sqm_effective_config '{"mode":"adaptive","device":"rmnet_data1","adaptive":{"follow_cellular":true}}'
'''
  result=subprocess.run(['sh','-c',code],capture_output=True,text=True)
  self.assertEqual(result.returncode,0,result.stderr);self.assertEqual(json.loads(result.stdout)['device'],'rmnet_data0')
if __name__=='__main__':unittest.main()
