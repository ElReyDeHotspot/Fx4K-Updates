"""Authenticated controls, account gating, native route JSON and isolated ownership."""
import json,os,subprocess,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
class Speedify(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name)
  for d in ['bin','run','config','lib']:(self.root/d).mkdir()
  (self.root/'native.sh').write_text(f'QM_ROOT="{self.root}"\nQM_RUN="$QM_ROOT/run"\nexport QM_ROOT QM_RUN\nPATH="$QM_ROOT/bin:$PATH";export PATH\numask 077\nnative_identity_guard(){{ [ "${{BAD_DEVICE:-0}}" = 0 ]; }}\n')
  core=(BASE/'runtime/speedify-native.sh').read_text().replace('sp_base=/data/qmi-speedify',f'sp_base="{self.root}/vendor"').replace('sp_ns_dir=/etc/netns/qmi-speedify',f'sp_ns_dir="{self.root}/netns"')
  (self.root/'core.sh').write_text(core)
  (self.root/'speedify-native.sh').write_text(core+r'''
sp_installed(){ return 0; }
sp_running(){ return 0; }
sp_cli(){
 printf '%s\n' "$*" >> "$QM_ROOT/cli-calls"
 case "$*" in
 state) printf '{"state":"%s"}\n' "${TEST_STATE:-LOGGED_IN}";;
 'pep off') [ "${TEST_PEP_LOCKED:-0}" = 0 ] || return 1;echo '{}';;
 activationcode) if [ "${BAD_URL:-0}" = 1 ];then echo '{"activationCode":"TEST123","activationUrl":"https://evil.invalid/activate"}';else echo '{"activationCode":"TEST123","activationUrl":"https://my.speedify.com/activate?activationCode=TEST123&role=router"}';fi;;
 *) echo '{}';;
 esac
}
sp_start(){ echo start >> "$QM_ROOT/changes"; }
sp_stop(){ echo stop >> "$QM_ROOT/changes"; }
sp_lan_off(){ echo lan_off >> "$QM_ROOT/changes"; }
sp_collect_status(){ :; }
sp_status(){ jq -n --slurpfile config "$sp_config" '{success:true,config:$config[0]}'; }
''')
  (self.root/'api.sh').write_text((BASE/'runtime/speedify-api.sh').read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"'))
  (self.root/'config/speedify.json').write_text(json.dumps({'schema':1,'installed':True,'boot_enabled':False,'connect_requested':False}))
  (self.root/'lib/cgi_base.sh').write_text(Path(os.environ['ESIM_CGI_BASE']).read_text().replace('/data/qmanager-inseego',str(self.root)))
  (self.root/'lib/cgi_auth.sh').write_text('require_auth(){ [ "${TEST_AUTH:-0}" = 1 ] && return 0;echo \'{"success":false}\';exit 0; }\n')
  self.exe('ip',r'''#!/usr/bin/env python3
import json,os,sys
from pathlib import Path
r=Path(os.environ['QM_ROOT']);a=sys.argv[1:];s=json.loads((r/'ip.json').read_text())
with (r/'ip-calls').open('a') as f:f.write(json.dumps(a)+'\n')
if a==['-j','rule','show']:print(json.dumps(s.get('rules',[])))
elif a[:4]==['-4','route','show','table']:sys.exit(0)
elif a[:2]==['link','show']:sys.exit(1)
elif a==['-j','-4','route','show','table','all']:print(json.dumps(s.get('routes',[])))
elif a==['-j','link','show']:print(json.dumps(s.get('links',[{'ifname':'rmnet_data1','flags':['UP']},{'ifname':'qmwan0','flags':['UP']} ])))
elif a==['-j','-4','route','show','dev','br-lan']:print('[{"dst":"192.168.1.0/24","scope":"link"}]')
elif a[:4]==['-j','link','show','dev']:print('[{"flags":["UP"],"ifalias":"QMI-SPEEDIFY-1"}]')
else:print('[]')
''')
  self.exe('iptables','#!/bin/sh\nexit 0\n');self.exe('nft','#!/bin/sh\necho \'{"nftables":[{"chain":{"comment":"FOREIGN"}}]}\'\n')
  self.exe('ubus','#!/bin/sh\necho "$*" >> "$QM_ROOT/ubus-calls"\necho \'{}\'\n')
  self.ipstate({})
 def exe(self,name,body):
  p=self.root/'bin'/name;p.write_text(body);p.chmod(0o755)
 def ipstate(self,value):(self.root/'ip.json').write_text(json.dumps(value))
 def env(self,**extra):return os.environ|{'QM_ROOT':str(self.root),'QM_RUN':str(self.root/'run'),'PATH':str(self.root/'bin')+':'+os.environ['PATH']}|extra
 def shell(self,code):return subprocess.run(['sh','-c',f'. "{self.root}/core.sh";'+code],capture_output=True,text=True,timeout=10,env=self.env())
 def post(self,body,method='POST',**extra):
  raw=json.dumps(body);r=subprocess.run(['sh',str(self.root/'api.sh')],input=raw,capture_output=True,text=True,timeout=10,env=self.env(REQUEST_METHOD=method,CONTENT_TYPE='application/json',CONTENT_LENGTH=str(len(raw)),HTTP_HOST='192.168.1.1',HTTP_ORIGIN='http://192.168.1.1',TEST_AUTH='1',**extra));self.assertIn('{',r.stdout,r.stderr);return json.loads(r.stdout[r.stdout.index('{'):])
 def calls(self):return (self.root/'cli-calls').read_text() if (self.root/'cli-calls').exists() else ''
 def web_action(self,action,**extra):
  src=(BASE/'runtime/speedify-web-action.sh').read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"')
  (self.root/'web-action.sh').write_text(src)
  return subprocess.run(['sh',str(self.root/'web-action.sh'),action],capture_output=True,text=True,timeout=10,env=self.env(**extra))
 def test_official_gui_connect_hook_gates_account_and_updates_lan_intent(self):
  for extra in [{'TEST_STATE':'LOGGED_OUT'},{'TEST_PEP_LOCKED':'1'},{'BAD_DEVICE':'1'}]:
   self.assertNotEqual(self.web_action('connect',**extra).returncode,0)
   self.assertFalse(json.loads((self.root/'config/speedify.json').read_text())['connect_requested'])
  self.assertEqual(self.web_action('connect').returncode,0)
  self.assertTrue(json.loads((self.root/'config/speedify.json').read_text())['connect_requested'])
  self.assertIn('pep off\ntransport udp\nroute default on',self.calls())
 def test_official_gui_disconnect_restores_native_lan(self):
  self.web_action('connect');self.assertEqual(self.web_action('disconnect').returncode,0)
  self.assertFalse(json.loads((self.root/'config/speedify.json').read_text())['connect_requested'])
  self.assertIn('lan_off',(self.root/'changes').read_text())
  self.assertNotEqual(self.web_action('reboot').returncode,0)
 def test_optional_install_schedules_publisher_worker_without_preinstalled_client(self):
  p=self.root/'speedify-native.sh';p.write_text(p.read_text()+'\nsp_installed(){ return 1; }\n')
  self.assertTrue(self.post({'action':'install','confirmed':True})['success'])
  calls=(self.root/'ubus-calls').read_text()
  self.assertIn('qmi-speedify-install',calls);self.assertIn('speedify-install.sh',calls)
  self.assertEqual(self.calls(),'')
  self.assertEqual(json.loads((self.root/'run/speedify-job.json').read_text())['status'],'running')
 def status_fixture(self):
  (self.root/'speedify.json').write_bytes((BASE/'runtime/speedify.json').read_bytes())
 def test_fresh_uninstalled_status_is_valid_json_without_cache_or_config(self):
  self.status_fixture();(self.root/'config/speedify.json').unlink()
  r=self.shell('sp_status');self.assertEqual(r.returncode,0,r.stderr);v=json.loads(r.stdout)
  self.assertTrue(v['success']);self.assertFalse(v['installed']);self.assertFalse(v['boot_enabled']);self.assertEqual(v['adapters'],[])
 def test_empty_corrupt_wrong_shape_status_inputs_use_safe_defaults(self):
  self.status_fixture()
  for raw in ['', '{', '[]', 'null', '{"read_mono":"bad","adapters":{},"state":[],"settings":[],"account":[]}']:
   for name in ['speedify-live.json','speedify-job.json','speedify-uplinks.json']:(self.root/'run'/name).write_text(raw)
   (self.root/'config/speedify.json').write_text(raw)
   r=self.shell('sp_status');self.assertEqual(r.returncode,0,(raw,r.stderr));v=json.loads(r.stdout)
   self.assertTrue(v['success']);self.assertEqual(v['adapters'],[]);self.assertFalse(v['boot_enabled'])
 def test_interrupted_install_does_not_leave_status_permanently_running(self):
  self.status_fixture();(self.root/'run/speedify-job.json').write_text('{"status":"running","message":"Downloading"}')
  r=self.shell('sp_status');self.assertEqual(r.returncode,0,r.stderr);v=json.loads(r.stdout)
  self.assertEqual(v['job']['status'],'error');self.assertFalse(v['install_running'])
 def test_active_install_remains_busy_even_when_job_file_is_missing(self):
  self.status_fixture();r=self.shell('sp_install_running(){ return 0; };sp_status');self.assertEqual(r.returncode,0,r.stderr)
  self.assertTrue(json.loads(r.stdout)['install_running'])
 def test_empty_vendor_cli_replies_still_produce_valid_cache(self):
  r=self.shell('sp_installed(){ return 0; };sp_running(){ return 0; };sp_cli(){ :; };sp_collect_status')
  self.assertEqual(r.returncode,0,r.stderr);v=json.loads((self.root/'run/speedify-live.json').read_text());self.assertEqual(v['adapters'],[]);self.assertIsNone(v['settings'])
 def test_new_queued_install_is_busy_without_reporting_interrupted(self):
  import time
  self.status_fixture();(self.root/'run/speedify-job.json').write_text(json.dumps({'status':'running','message':'Queued','updated_at':int(time.time())}))
  r=self.shell('sp_status');self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(json.loads(r.stdout)['job']['status'],'running')
 def test_bad_adapter_and_account_field_types_do_not_break_page(self):
  self.status_fixture();(self.root/'run/speedify-live.json').write_text('{"adapters":[{"adapterID":"wifiwan0","state":{},"dataUsage":[]}],"account":{"email":{}}}')
  r=self.shell('sp_status');self.assertEqual(r.returncode,0,r.stderr);v=json.loads(r.stdout);self.assertIsNone(v['adapters'][0]['state']);self.assertIsNone(v['account']['email'])
 def test_authentication_origin_confirmation_and_model_guards(self):
  for extra,body in [({'TEST_AUTH':'0'},{'confirmed':True}),({'HTTP_ORIGIN':'http://evil.invalid'},{'confirmed':True}),({'BAD_DEVICE':'1'},{'confirmed':True}),({}, {'confirmed':False})]:
   env={'REQUEST_METHOD':'POST','CONTENT_TYPE':'application/json','HTTP_HOST':'192.168.1.1','HTTP_ORIGIN':'http://192.168.1.1','TEST_AUTH':'1'}|extra
   raw=json.dumps({'action':'connect'}|body);env['CONTENT_LENGTH']=str(len(raw));r=subprocess.run(['sh',str(self.root/'api.sh')],input=raw,capture_output=True,text=True,env=self.env(**env));self.assertFalse(json.loads(r.stdout[r.stdout.index('{'):])['success'])
  self.assertEqual(self.calls(),'')
 def test_logged_out_and_account_locked_never_enable_lan(self):
  for extra in [{'TEST_STATE':'LOGGED_OUT'},{'TEST_PEP_LOCKED':'1'}]:
   self.assertFalse(self.post({'action':'connect','confirmed':True},**extra)['success']);self.assertFalse(json.loads((self.root/'config/speedify.json').read_text())['connect_requested'])
 def test_connect_requests_udp_without_changing_host_routes_in_cgi(self):
  self.assertTrue(self.post({'action':'connect','confirmed':True})['success']);self.assertIn('pep off\ntransport udp\n',self.calls());self.assertTrue(json.loads((self.root/'config/speedify.json').read_text())['connect_requested']);self.assertFalse((self.root/'ip-calls').exists())
 def test_already_connected_tunnel_can_be_requested_for_lan(self):
  self.assertTrue(self.post({'action':'connect','confirmed':True},TEST_STATE='CONNECTED')['success']);self.assertTrue(json.loads((self.root/'config/speedify.json').read_text())['connect_requested']);self.assertNotIn('connect closest',self.calls())
 def test_mode_and_priority_reject_unexpected_arguments(self):
  for body in [{'action':'mode','mode':'speed;reboot'},{'action':'priority','adapter':'br-lan','priority':'always'},{'action':'priority','adapter':'cellular0','priority':'bogus'}]:self.assertFalse(self.post(body|{'confirmed':True})['success'])
  self.assertEqual(self.calls(),'')
 def test_activation_is_returned_only_for_vendor_origin_and_not_saved(self):
  v=self.post({'action':'activation','confirmed':True});self.assertTrue(v['success']);self.assertIn('role=router',v['activation']['url']);self.assertFalse(self.post({'action':'activation','confirmed':True},BAD_URL='1')['success']);self.assertNotIn('TEST123',(self.root/'config/speedify.json').read_text())
 def test_boot_preference_and_disconnect(self):
  self.assertTrue(self.post({'action':'boot','enabled':True,'confirmed':True})['success']);self.assertTrue(self.post({'action':'disconnect','confirmed':True})['success']);v=json.loads((self.root/'config/speedify.json').read_text());self.assertTrue(v['boot_enabled']);self.assertFalse(v['connect_requested']);self.assertIn('lan_off',(self.root/'changes').read_text())
 def test_route_ownership_accepts_native_string_ids_and_split_prefix(self):
  self.ipstate({'rules':[{'priority':881,'src':'10.253.238.2','table':'51038'},{'priority':883,'src':'all','dst':'10.253.238.0','dstlen':30,'table':'main'}]});self.assertEqual(self.shell('sp_route_owned').returncode,0)
 def test_foreign_route_preferences_and_ranges_are_not_adopted(self):
  for rule in [{'priority':881,'src':'192.0.2.1','table':'51038'},{'priority':883,'dst':'10.253.238.0','dstlen':16,'table':'main'},{'priority':890,'iif':'br-lan','table':'123'}]:self.ipstate({'rules':[rule]});self.assertNotEqual(self.shell('sp_route_owned').returncode,0)
 def test_owned_routes_are_not_reused_as_physical_wan_discovery(self):
  self.ipstate({'routes':[{'dst':'default','dev':'rmnet_data0','gateway':'192.0.0.1','table':'51037'},{'dst':'default','dev':'rmnet_data1','gateway':'192.0.0.1','table':'3'},{'dst':'default','dev':'qmwan0','gateway':'192.168.4.1','table':'7'}]})
  r=self.shell('sp_wan_route(){ printf "%s\\n" "$*" >> "$QM_ROOT/wan-calls"; };sp_fw4(){ :; };sp_chain(){ :; };sp_reconcile');self.assertEqual(r.returncode,0,r.stderr);calls=(self.root/'wan-calls').read_text();self.assertIn('rmnet_data1',calls);self.assertNotIn('rmnet_data0',calls)
 def test_lan_rule_requires_connected_and_requested_and_falls_back(self):
  r=self.shell('sp_lan_sync LOGGED_IN');self.assertEqual(r.returncode,0,r.stderr);self.assertFalse((self.root/'run/speedify-lan-active').exists())
  p=self.root/'config/speedify.json';v=json.loads(p.read_text());v['connect_requested']=True;p.write_text(json.dumps(v));self.assertEqual(self.shell('sp_lan_sync CONNECTED').returncode,0);self.assertTrue((self.root/'run/speedify-lan-active').exists());self.assertEqual(self.shell('sp_lan_sync CONNECTING').returncode,0);self.assertFalse((self.root/'run/speedify-lan-active').exists())
  calls=(self.root/'ip-calls').read_text();self.assertIn('100.64.0.0/10',calls);self.assertIn('10.0.0.0/8',calls);self.assertIn('"throw"',calls)
 def test_foreign_fw4_chain_is_not_flushed(self):
  r=self.shell('sp_fw4 \'{"cell":null,"wifi":null}\'');self.assertNotEqual(r.returncode,0)
 def test_concurrent_status_collectors_do_not_share_temporary_files(self):
  code='sp_installed(){ return 0; };sp_running(){ return 0; };sp_cli(){ case "$*" in state) echo \'{"state":"LOGGED_OUT"}\';;"show adapters") echo \'[]\';;*) echo \'{}\';;esac; };sp_collect_status'
  processes=[subprocess.Popen(['sh','-c',f'. "{self.root}/core.sh";'+code],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,env=self.env()) for _ in range(8)]
  for p in processes:
   out,err=p.communicate(timeout=10);self.assertEqual(p.returncode,0,err)
  self.assertEqual(json.loads((self.root/'run/speedify-live.json').read_text())['state'],'LOGGED_OUT')
 def test_owned_persistent_namespace_config_can_be_reused_after_boot(self):
  p=self.root/'netns';p.mkdir(mode=0o700);(p/'resolv.conf').write_text('# QMI-SPEEDIFY-1\nnameserver 1.1.1.1\n');r=self.shell('sp_ns_setup');self.assertEqual(r.returncode,0,r.stderr);self.assertTrue((p/'resolv.conf').exists())
 def test_unknown_persistent_namespace_config_is_not_adopted(self):
  p=self.root/'netns';p.mkdir();(p/'resolv.conf').write_text('untouched');r=self.shell('sp_ns_setup');self.assertNotEqual(r.returncode,0);self.assertEqual((p/'resolv.conf').read_text(),'untouched')
if __name__=='__main__':unittest.main()
