"""Isolated tests for the reversible firmware OTA URL switch."""
import json,os,subprocess,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
class FirmwareOTA(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name)
  for d in ['bin','vendor','config','state','run','lib','proc/self','etc/rc3.d','etc/rc4.d']:(self.root/d).mkdir(parents=True,exist_ok=True)
  self.target=self.root/'vendor/nua-config.xml';self.original=('<Config><Other>untouched</Other>'+''.join('<url><value>https://fota.'+('production' if i<2 else 'test')+'.nvtl.mifiupdates.com'+('/node/Inseego-elkhorn' if i>11 else '')+'</value></url>' for i in range(19))+'</Config>\n').encode();self.target.write_bytes(self.original);self.target.chmod(0o755)
  (self.root/'proc/uptime').write_text('1000.50 0\n');(self.root/'proc/self/mountinfo').write_text('');self.state({'poll':1,'fumo':1,'battery_threshold':40,'nuad':True,'fotad':True,'pid':100,'nua_state':2,'fota_state':0})
  self.makeproc(100,90000)
  for name in ['firmware-ota-native.sh','firmware-ota-worker.sh','firmware-ota-api.sh','firmware-ota-boot.sh','firmware-ota-default.sh']:
   s=(BASE/'runtime'/name).read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"').replace('/opt/nvtl/etc/nua/config.xml',str(self.target)).replace('/opt/nvtl/bin',str(self.root/'vendor')).replace('/data/nvtldata/data/branding/etc/nua/config.xml',str(self.root/'vendor/branding-config.xml')).replace('ota_proc=/proc','ota_proc='+str(self.root/'proc'))
   for level in [3,4]:s=s.replace(f'/etc/rc{level}.d',str(self.root/f'etc/rc{level}.d'))
   (self.root/name).write_text(s)
  (self.root/'native.sh').write_text(f'QM_ROOT="{self.root}"\nQM_RUN="$QM_ROOT/run"\nPATH="$QM_ROOT/bin:$PATH"\nexport QM_ROOT QM_RUN PATH\numask 077\nnative_identity_guard(){{ [ "${{BAD_DEVICE:-0}}" = 0 ]; }}\n')
  (self.root/'network.sh').write_text('net_spawn(){ echo "$2" > "$QM_RUN/spawned"; }\n')
  self.assertTrue(os.environ.get('ESIM_CGI_BASE'));(self.root/'lib/cgi_base.sh').write_text(Path(os.environ['ESIM_CGI_BASE']).read_text().replace('/data/qmanager-inseego',str(self.root)))
  (self.root/'lib/cgi_auth.sh').write_text('require_auth(){ [ "${TEST_AUTH:-0}" = 1 ] && return 0;printf "Status: 401 Unauthorized\\n";cgi_headers;echo \'{"success":false}\';exit 0; }\n')
  self.exe('bin/stat','#!/bin/sh\nif [ "$1:$2" = "-c:%u" ];then echo 0;else /usr/bin/stat "$@";fi\n');self.exe('bin/chcon','#!/bin/sh\nexit 0\n');self.exe('bin/uci','#!/bin/sh\necho 3\n');self.exe('vendor/nuad','#!/bin/sh\nexit 0\n')
  self.exe('vendor/ctl',r'''#!/usr/bin/env python3
import json,os,sys
from pathlib import Path
r=Path(os.environ['QM_ROOT']);p=r/'fixture.json';s=json.loads(p.read_text());kind=sys.argv[1];args=sys.argv[2:]
with (r/'calls').open('a') as f:f.write(json.dumps([kind,*args])+'\n')
def save():
 t=r/'fixture.new';t.write_text(json.dumps(s));t.replace(p)
if kind=='pidof':
 if args[0]=='nuad' and s['nuad']:print(s['pid']);sys.exit(0)
 if args[0]=='fotad' and s['fotad']:print(50);sys.exit(0)
 sys.exit(1)
if kind=='ubus':print(json.dumps({'status':s['fota_state']}) if 'sysinterface.fota' in args else '{}');sys.exit(0)
if kind=='mount':
 source=Path(args[-2]);target=Path(args[-1]);target.rename(target.with_name(target.name+'.underlying'));os.link(source,target);info=r/'proc/self/mountinfo';info.write_text(info.read_text()+f'7 1 0:1 / {target} rw - tmpfs test rw\n');sys.exit(0)
if kind=='umount':
 target=Path(args[0]);target.unlink();target.with_name(target.name+'.underlying').rename(target);info=r/'proc/self/mountinfo';info.write_text(''.join(x for x in info.read_text().splitlines(True) if x.split()[4]!=str(target)));sys.exit(0)
if kind=='nua':
 if args[0]=='restart' and os.environ.get('RELOAD_FAIL')=='1':sys.exit(1)
 assert args[0] in ['restart','start'];s['nuad']=True;s['pid']+=1;s['loaded_hash']=__import__('hashlib').sha256((r/'vendor/nua-config.xml').read_bytes()).hexdigest();save()
 d=r/'proc'/str(s['pid']);d.mkdir();(d/'exe').symlink_to(r/'vendor/nuad');(d/'stat').write_text(f'{s["pid"]} (nuad) S '+'0 '*18+'100100 0\n');sys.exit(0)
if kind=='cli':
 cmd=args[0]
 if cmd=='get_auto_poll_enabled':print(f'auto_poll_enabled=[{s["poll"]}]')
 elif cmd=='set_auto_poll_enabled':
  if os.environ.get('READBACK_FAIL')!='1':s['poll']=int(args[1]);save()
  print('No change needed.')
 elif cmd=='status':
  print('su_api_get_status returned 0 (NUA: success.)');print('state= [2] (SU_STATE_IDLE)' if s['nua_state']==2 else 'state= [7] (SU_STATE_INSTALLING)')
 else:raise RuntimeError('Unexpected CLI operation: '+cmd)
 sys.exit(0)
raise RuntimeError('Unexpected operation: '+kind)
''')
  for name,kind in [('bin/pidof','pidof'),('bin/ubus','ubus'),('bin/mount','mount'),('bin/umount','umount'),('vendor/nua_cli','cli'),('vendor/nua.sh','nua')]:self.exe(name,f'#!/bin/sh\nexec "{self.root}/vendor/ctl" {kind} "$@"\n')
 def exe(self,name,text):p=self.root/name;p.write_text(text);p.chmod(0o755)
 def makeproc(self,pid,ticks):
  d=self.root/'proc'/str(pid);d.mkdir();(d/'exe').symlink_to(self.root/'vendor/nuad');(d/'stat').write_text(f'{pid} (nuad) S '+'0 '*18+str(ticks)+' 0\n')
 def state(self,value=None):
  p=self.root/'fixture.json'
  if value is not None:p.write_text(json.dumps(value))
  return json.loads(p.read_text())
 def worker(self,action,**extra):
  r=subprocess.run(['sh',str(self.root/'firmware-ota-worker.sh'),action],env=dict(os.environ,**extra),text=True,capture_output=True,timeout=40);return r,json.loads((self.root/'run/firmware-ota-job.json').read_text())
 def api(self,value=None,**extra):
  b=json.dumps(value) if value else '';env=dict(os.environ,TEST_AUTH='1',REQUEST_METHOD='POST' if value else 'GET',CONTENT_LENGTH=str(len(b)),HTTP_HOST='router',HTTP_ORIGIN='http://router');env.update(extra)
  r=subprocess.run(['sh',str(self.root/'firmware-ota-api.sh')],input=b,env=env,text=True,capture_output=True,timeout=15);self.assertEqual(r.returncode,0,r.stderr);return json.loads(r.stdout.split('\n\n',1)[1])
 def block(self):
  r,j=self.worker('block');self.assertEqual(r.returncode,0,(j,r.stderr));self.assertTrue(self.api()['blocked'])
 def test_default_startup_entry_runs_policy_outside_dispatcher(self):
  result=subprocess.run(['sh',str(self.root/'firmware-ota-default.sh')],env=dict(os.environ),capture_output=True,text=True,timeout=40)
  self.assertEqual(result.returncode,0,result.stderr);self.assertTrue(self.api()['blocked'])
  self.assertTrue((self.root/'state/firmware-ota-default-off-v1.json').exists())
 def test_update_defaults_missing_or_previously_enabled_policy_off(self):
  self.assertFalse((self.root/'config/firmware-ota.json').exists())
  r,j=self.worker('default-off');self.assertEqual(r.returncode,0,(j,r.stderr))
  self.assertTrue(self.api()['blocked']);self.assertTrue(json.loads((self.root/'state/firmware-ota-default-off-v1.json').read_text())['applied'])
 def test_explicit_on_after_default_is_preserved_on_subsequent_starts(self):
  self.assertEqual(self.worker('default-off')[0].returncode,0)
  self.assertEqual(self.worker('allow')[0].returncode,0)
  calls=(self.root/'calls').read_text()
  self.assertEqual(self.worker('default-off')[0].returncode,0)
  self.assertEqual((self.root/'calls').read_text(),calls);self.assertTrue(self.api()['enabled'])
 def test_busy_updater_does_not_record_default_as_applied(self):
  s=self.state();s['nua_state']=7;self.state(s)
  self.assertNotEqual(self.worker('default-off')[0].returncode,0)
  self.assertFalse((self.root/'state/firmware-ota-default-off-v1.json').exists())
 def test_previously_enabled_device_is_migrated_to_off_once(self):
  self.block();self.assertEqual(self.worker('allow')[0].returncode,0)
  self.assertEqual(self.worker('default-off')[0].returncode,0);self.assertTrue(self.api()['blocked'])
 def test_auth_origin_confirmation_and_actions(self):
  self.assertFalse(self.api(TEST_AUTH='0')['success'])
  for body,extra in [({'action':'block','confirmed':True},{'HTTP_ORIGIN':'https://evil.test'}),({'action':'block'},{}),({'action':'install','confirmed':True},{}),({'action':'block','confirmed':True},{'BAD_DEVICE':'1'})]:self.assertFalse(self.api(body,**extra)['success'])
  self.assertFalse((self.root/'calls').exists())
 def test_off_redirects_every_configured_url_without_changing_vendor_file(self):
  self.block();self.assertEqual(self.target.read_bytes().count(b'https://127.0.0.1:9'),19);self.assertEqual((self.root/'vendor/nua-config.xml.underlying').read_bytes(),self.original);s=self.state();self.assertEqual(s['poll'],0);self.assertEqual(s['fumo'],1);self.assertTrue(s['fotad']);self.assertTrue(s['nuad']);self.assertEqual(s['battery_threshold'],40)
 def test_on_restores_exact_original_and_polling(self):
  self.block();r,j=self.worker('allow');self.assertEqual(r.returncode,0,(j,r.stderr));self.assertEqual(self.target.read_bytes(),self.original);self.assertEqual(self.target.stat().st_mode&0o777,0o755);self.assertEqual(self.state()['poll'],1);self.assertTrue(self.api()['enabled']);self.assertFalse((self.root/'state/firmware-ota-url-backup').exists());self.assertFalse((self.root/'etc/rc3.d/S94qmanager-ota').exists())
 def test_current_policy_is_snapshotted_again(self):
  self.block();self.assertEqual(self.worker('allow')[0].returncode,0);s=self.state();s['poll']=0;self.state(s);self.block();self.assertEqual(self.worker('allow')[0].returncode,0);self.assertEqual(self.state()['poll'],0)
 def test_active_or_unknown_update_is_not_reloaded(self):
  for key in ['nua_state','fota_state']:
   s=self.state();s[key]=7;self.state(s);r,j=self.worker('block');self.assertNotEqual(r.returncode,0);self.assertIn('busy',j['message']);self.assertEqual(self.target.read_bytes(),self.original);s[key]=2 if key=='nua_state' else 0;self.state(s)
 def test_poll_readback_failure_does_not_claim_off(self):
  r,j=self.worker('block',READBACK_FAIL='1');self.assertNotEqual(r.returncode,0);self.assertFalse(self.api()['blocked']);self.assertEqual(self.target.read_bytes(),self.original)
 def test_foreign_config_is_not_overwritten(self):
  self.target.write_text('<Config>https://other.example/</Config>');r,j=self.worker('block');self.assertNotEqual(r.returncode,0);self.assertEqual(self.target.read_text(),'<Config>https://other.example/</Config>')
 def test_foreign_hook_is_not_overwritten(self):
  p=self.root/'etc/rc3.d/S94qmanager-ota';p.write_text('foreign owner\n');self.assertNotEqual(self.worker('block')[0].returncode,0);self.assertEqual(p.read_text(),'foreign owner\n')
 def test_corrupt_backup_prevents_restore(self):
  self.block();(self.root/'state/firmware-ota-url-backup/nua-config.xml').write_text('bad');self.assertNotEqual(self.worker('allow')[0].returncode,0);self.assertEqual(self.target.read_bytes().count(b'https://127.0.0.1:9'),19)
 def test_failed_reload_recovers_original_view_and_keeps_service_running(self):
  r,j=self.worker('block',RELOAD_FAIL='1');self.assertNotEqual(r.returncode,0);self.assertEqual(self.target.read_bytes(),self.original);self.assertTrue(self.state()['nuad']);self.assertTrue(self.state()['fotad']);self.assertEqual(self.state()['poll'],0);self.assertFalse(self.api()['blocked'])
 def test_idempotent_off_does_not_restart_again(self):
  self.block();pid=self.state()['pid'];self.block();self.assertEqual(pid,self.state()['pid'])
 def test_boot_applies_override_before_normal_updater_start(self):
  self.block();env=dict(os.environ,QM_ROOT=str(self.root));subprocess.run([str(self.root/'bin/umount'),str(self.target)],env=env,check=True);(self.root/'run/firmware-ota-mounted-at').unlink();before=(self.root/'calls').read_text();r=subprocess.run(['sh',str(self.root/'firmware-ota-boot.sh')],env=os.environ,text=True,capture_output=True);self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(self.target.read_bytes().count(b'https://127.0.0.1:9'),19);self.assertNotIn('["nua",',(self.root/'calls').read_text()[len(before):])
 def test_foreign_mount_is_not_unmounted_or_replaced(self):
  (self.root/'proc/self/mountinfo').write_text(f'7 1 0:1 / {self.target} rw - tmpfs foreign rw\n');self.assertNotEqual(self.worker('block')[0].returncode,0);self.assertEqual(self.target.read_bytes(),self.original)
 def test_only_compiled_worker_action_is_spawned(self):
  self.assertTrue(self.api({'action':'block','confirmed':True,'path':'/etc/other'})['success']);self.assertEqual(json.loads((self.root/'run/spawned').read_text()),['/bin/sh',str(self.root/'firmware-ota-worker.sh'),'block'])
 def test_branding_and_fallback_configs_are_both_redirected_and_restored(self):
  brand=self.root/'vendor/branding-config.xml';brand.write_bytes(self.original.replace(b'untouched',b'carrier'));brand.chmod(0o644);original=brand.read_bytes()
  self.block();self.assertEqual(brand.read_bytes().count(b'https://127.0.0.1:9'),19);self.assertEqual(self.target.read_bytes().count(b'https://127.0.0.1:9'),19)
  r,j=self.worker('allow');self.assertEqual(r.returncode,0,(j,r.stderr));self.assertEqual(brand.read_bytes(),original);self.assertEqual(brand.stat().st_mode&0o777,0o644);self.assertEqual(self.target.read_bytes(),self.original)
 def test_unknown_branding_server_prevents_partial_claim(self):
  brand=self.root/'vendor/branding-config.xml';brand.write_text('<Config>https://other.example/</Config>');self.assertNotEqual(self.worker('block')[0].returncode,0);self.assertEqual(self.target.read_bytes(),self.original)
if __name__=='__main__':unittest.main()
