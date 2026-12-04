"""Recorder read access and foreign-startup-file protection."""
import json,os,subprocess,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
class RecorderAPI(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name)
  for d in ['bin','lib','run','recorder','recorder/boots']:(self.root/d).mkdir()
  (self.root/'recorder/QMI-REBOOT-RECORDER-1').write_text('1\n')
  (self.root/'native.sh').write_text(f'QM_ROOT="{self.root}"\nQM_RUN="$QM_ROOT/run"\nPATH="$QM_ROOT/bin:$PATH";export PATH\n')
  (self.root/'reboot-recorder-native.sh').write_text((BASE/'runtime/reboot-recorder-native.sh').read_text().replace('rr_root=/data/qmi-reboot-recorder',f'rr_root="{self.root}/recorder"'))
  (self.root/'api.sh').write_text((BASE/'runtime/www/cgi-bin/quecmanager/system/reboot_recorder.sh').read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"'))
  (self.root/'lib/cgi_base.sh').write_text(Path(os.environ['ESIM_CGI_BASE']).read_text().replace('/data/qmanager-inseego',str(self.root)))
  (self.root/'lib/cgi_auth.sh').write_text('require_auth(){ [ "${TEST_AUTH:-0}" = 1 ] && return 0;echo \'{"success":false}\';exit 0; }\n')
  p=self.root/'bin/ubus';p.write_text('#!/bin/sh\necho \'{"qmi-reboot-recorder":{"instances":{"snapshots":{"running":true},"events":{"running":true}}}}\'\n');p.chmod(0o755)
 def test_status_requires_authentication_and_is_read_only(self):
  for method,auth,want in [('GET','1',True),('GET','0',False),('POST','1',False)]:
   r=subprocess.run(['sh',str(self.root/'api.sh')],env=os.environ|{'REQUEST_METHOD':method,'TEST_AUTH':auth},capture_output=True,text=True,timeout=10);v=json.loads(r.stdout[r.stdout.index('{'):]);self.assertEqual(v['success'],want)
   if want:self.assertTrue(v['running']);self.assertEqual(v['boots'],[])
 def test_foreign_hook_is_not_overwritten(self):
  p=self.root/'startup';p.write_text('#!/bin/sh\necho foreign\n');r=subprocess.run(['sh','-c',f'. "{self.root}/reboot-recorder-native.sh";rr_hook "{p}" bootstrap'],capture_output=True,text=True);self.assertNotEqual(r.returncode,0);self.assertEqual(p.read_text(),'#!/bin/sh\necho foreign\n')
 def test_hook_temporary_symlink_is_not_followed(self):
  target=self.root/'private';target.write_text('untouched');p=self.root/'startup';Path(str(p)+'.new').symlink_to(target);r=subprocess.run(['sh','-c',f'. "{self.root}/reboot-recorder-native.sh";rr_hook "{p}" bootstrap'],capture_output=True,text=True);self.assertNotEqual(r.returncode,0);self.assertEqual(target.read_text(),'untouched')
 def test_battery_endpoint_auth_freshness_and_absence(self):
  import time
  api=(BASE/'runtime/www/cgi-bin/quecmanager/system/battery.sh').read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"').replace('/data/qmi-reboot-recorder',str(self.root/'recorder'))
  (self.root/'battery.sh').write_text(api)
  for auth,age,present,percent,want in [('1',0,False,0,None),('1',0,True,78,78),('1',120,True,78,None),('0',0,True,78,None)]:
   (self.root/'recorder/heartbeat.json').write_text(json.dumps({'utc':int(time.time())-age,'power':{'battery_installed':present,'battery_percent':percent}}))
   r=subprocess.run(['sh',str(self.root/'battery.sh')],env=os.environ|{'REQUEST_METHOD':'GET','TEST_AUTH':auth},capture_output=True,text=True,timeout=10);v=json.loads(r.stdout[r.stdout.index('{'):]);self.assertEqual(v.get('percentage'),want)
   if auth=='1':self.assertEqual(v['installed'],present if age==0 else None)
 def test_sourced_startup_and_shutdown_hooks_return_to_dispatcher(self):
  (self.root/'recorder/engine.sh').write_text('#!/bin/sh\nprintf "child:%s\\n" "$1"\nexit 0\n')
  for mode in ['bootstrap','shutdown']:
   p=self.root/('hook-'+mode);code=f'. "{self.root}/reboot-recorder-native.sh";rr_hook "{p}" {mode};. "{p}";printf "dispatcher-continued\\n"'
   r=subprocess.run(['sh','-c',code],capture_output=True,text=True);self.assertEqual(r.returncode,0,r.stderr);self.assertIn('child:'+mode,r.stdout);self.assertIn('dispatcher-continued',r.stdout)
   code=f'while IFS= read -r command;do eval "$command";done < "{p}";printf "native-dispatcher-continued\\n"'
   r=subprocess.run(['sh','-c',code],capture_output=True,text=True);self.assertEqual(r.returncode,0,r.stderr);self.assertIn('child:'+mode,r.stdout);self.assertIn('native-dispatcher-continued',r.stdout)
if __name__=='__main__':unittest.main()
