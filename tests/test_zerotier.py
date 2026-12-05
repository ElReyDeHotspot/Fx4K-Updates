"""Isolated CGI, local API, ownership and access-rule tests; no real VPN joins."""
import hashlib,json,os,subprocess,tempfile,unittest,fcntl,threading
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
ID='1234567890abcdef'
class ZeroTier(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name)
  for d in ['bin','config','state','run','lib']:(self.root/d).mkdir()
  for name in ['zerotier-native.sh','zerotier-api.sh','zerotier-startup.sh','service.sh']:
   (self.root/name).write_text((BASE/'runtime'/name).read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"').replace('[ -c /dev/net/tun ]','[ -f "$QM_ROOT/tun" ]'))
  (self.root/'native.sh').write_text(f'QM_ROOT="{self.root}"\nQM_RUN="$QM_ROOT/run"\nexport QM_ROOT QM_RUN\nPATH="$QM_ROOT/bin:$PATH";export PATH\numask 077\nnative_identity_guard(){{ [ "${{BAD_DEVICE:-0}}" = 0 ]; }}\n')
  (self.root/'network.sh').write_text('net_spawn(){ ctl spawn "$1" "$2" >/dev/null; }\nts_boot(){ return 1; }\n')
  self.assertTrue(os.environ.get('ESIM_CGI_BASE'))
  (self.root/'lib/cgi_base.sh').write_text(Path(os.environ['ESIM_CGI_BASE']).read_text().replace('/data/qmanager-inseego',str(self.root)))
  (self.root/'lib/cgi_auth.sh').write_text('require_auth(){ [ "${TEST_AUTH:-0}" = 1 ] && return 0;printf "Status: 401 Unauthorized\\n";cgi_headers;echo \'{"success":false}\';exit 0; }\n')
  self.exe('bin/zerotier-one','#!/bin/sh\necho 1.16.2\n');(self.root/'tun').touch()
  (self.root/'zerotier.json').write_text(json.dumps({'version':'1.16.2','sha256':hashlib.sha256((self.root/'bin/zerotier-one').read_bytes()).hexdigest()}))
  self.state({'services':{},'networks':{},'chains':{},'calls':[]})
  self.exe('bin/ctl',r'''#!/usr/bin/env python3
import json,os,sys
from pathlib import Path
r=Path(os.environ['QM_ROOT']);p=r/'fixture.json';s=json.loads(p.read_text());kind=sys.argv[1];a=sys.argv[2:]
def save():p.write_text(json.dumps(s))
def done(value=None,rc=0):
 save()
 if value is not None:print(json.dumps(value))
 sys.exit(rc)
s['calls'].append([kind,*a])
if kind=='spawn':
 s['services'][a[0]]={'instances':{'worker':{'running':True,'pid':None}}}
 if a[0]=='qmi-zerotier':(r/'state/zerotier/authtoken.secret').write_text('TESTsecretTOKEN')
 done({})
if kind=='ubus':
 data=json.loads(a[3]) if len(a)>3 else {}
 if a[2]=='list':done({data['name']:s['services'][data['name']]} if data['name'] in s['services'] else {})
 if a[2]=='delete':s['services'].pop(data['name'],None);done({})
 if a[2]=='set':s['web_spec']=data;done({})
 raise RuntimeError(a)
if kind=='curl':
 token=sys.stdin.read();assert 'TESTsecretTOKEN' in token
 if os.environ.get('RPC_FAIL')=='1':done(rc=22)
 url=a[-1];path=url.split('39994',1)[1];method=a[a.index('-X')+1]
 if path=='/status':done({'address':'abcdef1234','version':'1.16.2','online':True,'secret':'NEVER_RETURN'})
 if path=='/peer':done([{'address':'1111111111','role':'PLANET','latency':15,'paths':[{'active':True}],'secret':'NEVER_RETURN'}])
 if path=='/network':done(list(s['networks'].values()))
 if path.startswith('/network/'):
  id=path.rsplit('/',1)[1]
  if method=='POST':
   body=json.loads(a[a.index('--data-binary')+1]);n=s['networks'].setdefault(id,{'id':id,'name':'Test network','status':'ACCESS_DENIED','portDeviceName':'ztabc123','assignedAddresses':[],'secret':'NEVER_RETURN'})
   if os.environ.get('READBACK_FAIL')!='1':n.update(body)
  if method=='DELETE':s['networks'].pop(id,None);done({})
  done(s['networks'].get(id),0 if id in s['networks'] else 22)
 raise RuntimeError(path)
if kind in ['iptables','ip6tables']:
 c=s['chains'].setdefault(kind,{'exists':False,'owned':False,'jump':False,'rules':[]});op=a[0];chain=a[1] if len(a)>1 else ''
 if op=='-S':done(rc=0 if c['exists'] else 1)
 if op=='-C':done(rc=0 if (c['jump'] if chain=='INPUT' else c['owned']) else 1)
 if op=='-N':c['exists']=True
 elif op=='-F':c['rules']=[];c['owned']=False
 elif op=='-A':
  c['rules'].append(a)
  if a[-1]=='RETURN':c['owned']=True
 elif op=='-I':c['jump']=True
 elif op=='-D':c['jump']=False
 elif op=='-X':c['exists']=False
 else:raise RuntimeError(a)
 done()
if kind=='ip':
 if 'br-lan' in a:print('2: br-lan inet 192.168.1.1/24 scope global br-lan')
 elif 'qmi-ts0' in a:print('3: qmi-ts0 inet 100.64.1.2/32 scope global qmi-ts0')
 else:print('5: ztabc123 inet 10.23.4.5/24 scope global ztabc123\n5: ztabc123 inet6 fd00::1/64 scope global ztabc123')
 done()
raise RuntimeError(kind)
''')
  for name in ['ubus','curl','iptables','ip6tables','ip']:self.exe('bin/'+name,f'#!/bin/sh\nexec "$QM_ROOT/bin/ctl" {name} "$@"\n')
  self.exe('bin/pidof','#!/bin/sh\nexit 1\n')
  self.exe('bin/sync','#!/bin/sh\nprintf "sync\\n" >> "$QM_ROOT/sync-calls"\n')
 def exe(self,name,text):p=self.root/name;p.write_text(text);p.chmod(0o755)
 def state(self,value=None):
  p=self.root/'fixture.json'
  if value is not None:p.write_text(json.dumps(value))
  return json.loads(p.read_text())
 def request(self,body=None,**env):
  raw=json.dumps(body) if body is not None else ''
  e=os.environ|{'TEST_AUTH':'1','REQUEST_METHOD':'POST' if body is not None else 'GET','CONTENT_LENGTH':str(len(raw)),'HTTP_HOST':'test.local','HTTP_ORIGIN':'http://test.local'}|env
  proc=subprocess.run(['sh',str(self.root/'zerotier-api.sh')],input=raw,text=True,capture_output=True,env=e,timeout=25)
  value=json.loads(proc.stdout[proc.stdout.index('{'):]) if '{' in proc.stdout else None
  self.assertIsNotNone(value,(proc.stdout,proc.stderr));return value
 def act(self,action,**values):return self.request({'action':action,'confirmed':True}|values)
 def shell(self,code):return subprocess.run(['sh','-c',f'. "{self.root}/native.sh";. "$QM_ROOT/network.sh";. "$QM_ROOT/zerotier-native.sh";'+code],text=True,capture_output=True,timeout=20)
 def startup(self):return subprocess.run(['sh',str(self.root/'zerotier-startup.sh')],text=True,capture_output=True,timeout=20)
 def installed(self):
  value=self.act('install');self.assertTrue(value['success'],value);self.assertTrue(value['daemon_running']);return value
 def test_status_before_install_and_secret_filtering(self):
  self.assertFalse(self.request()['installed']);v=self.installed();self.assertTrue(v['online']);self.assertNotIn('NEVER_RETURN',json.dumps(v));self.assertNotIn('TESTsecretTOKEN',json.dumps(v));self.assertFalse(v['boot_enabled'])
 def test_auth_origin_and_confirmation(self):
  self.assertFalse(self.request(TEST_AUTH='0')['success'])
  self.assertFalse(self.request({'action':'install','confirmed':True},HTTP_ORIGIN='https://foreign.example')['success'])
  self.assertFalse(self.request({'action':'install'})['success']);self.assertFalse((self.root/'state/zerotier').exists())
 def test_wrong_device_and_binary_hash_refused(self):
  self.assertFalse(self.request({'action':'install','confirmed':True},BAD_DEVICE='1')['success'])
  (self.root/'bin/zerotier-one').write_text('changed');self.assertFalse(self.act('install')['success'])
 def test_foreign_home_is_not_adopted(self):
  (self.root/'state/zerotier').mkdir();(self.root/'state/zerotier/keep').write_text('unchanged');self.assertFalse(self.act('install')['success']);self.assertEqual((self.root/'state/zerotier/keep').read_text(),'unchanged')
 def test_owned_partial_install_can_resume(self):
  home=self.root/'state/zerotier';home.mkdir();(home/'QMI-INSEEGO-ZEROTIER-1').write_text('1\n');self.assertTrue(self.installed()['readable'])
 def test_short_monitor_lock_handoff_does_not_reject_user_action(self):
  self.installed()
  with (self.root/'run/network-write.lock').open('w') as lock:
   fcntl.flock(lock,fcntl.LOCK_EX)
   timer=threading.Timer(0.7,lambda:fcntl.flock(lock,fcntl.LOCK_UN));timer.start()
   try:self.assertTrue(self.act('boot',enabled=True)['boot_enabled'])
   finally:timer.join()
 def test_join_and_leave_readback(self):
  self.installed();v=self.act('join',network_id=ID.upper());self.assertTrue(v['success']);n=v['networks'][0];self.assertTrue(n['allowManaged']);self.assertFalse(n['allowDefault']);self.assertFalse(n['allowDNS']);self.assertFalse(n['allowGlobal']);self.assertEqual(n['status'],'ACCESS_DENIED')
  self.assertEqual(self.act('leave',network_id=ID)['networks'],[])
 def test_invalid_network_ids_never_reach_api(self):
  self.installed()
  for id in ['bad','0000000000000000','1234567890abcde;','$(touch /tmp/x)xx']:
   self.assertFalse(self.act('join',network_id=id)['success'])
  self.assertEqual(self.state()['networks'],{})
 def test_settings_and_idempotent_join_preserve_saved_permissions(self):
  self.installed();self.act('join',network_id=ID);settings={'allowManaged':True,'allowGlobal':False,'allowDefault':True,'allowDNS':False}
  self.assertTrue(self.act('settings',network_id=ID,settings=settings)['success']);self.assertTrue(self.act('join',network_id=ID)['networks'][0]['allowDefault'])
 def test_mismatched_settings_readback_is_failure(self):
  self.installed();self.act('join',network_id=ID)
  v=self.request({'action':'settings','confirmed':True,'network_id':ID,'settings':{'allowManaged':True,'allowGlobal':False,'allowDefault':True,'allowDNS':False}},READBACK_FAIL='1');self.assertFalse(v['success'])
 def test_unreadable_service_does_not_claim_networks_empty(self):
  self.installed();v=self.request(RPC_FAIL='1');self.assertTrue(v['daemon_running']);self.assertFalse(v['readable']);self.assertFalse(v['networks_known'])
 def test_boot_toggle_stop_and_resume(self):
  self.installed();self.assertTrue(self.act('boot',enabled=True)['boot_enabled']);self.assertFalse(self.act('stop')['daemon_running']);self.assertEqual(self.shell('zt_resume').returncode,0);self.assertEqual(self.startup().returncode,0);self.assertTrue(self.request()['daemon_running']);self.assertFalse(self.act('boot',enabled=False)['boot_enabled'])
 def test_boot_worker_retries_network_lock_contention(self):
  self.installed();self.act('boot',enabled=True);self.act('stop')
  with (self.root/'run/network-write.lock').open('w') as lock:
   fcntl.flock(lock,fcntl.LOCK_EX);timer=threading.Timer(0.7,lambda:fcntl.flock(lock,fcntl.LOCK_UN));timer.start()
   try:r=self.startup()
   finally:timer.join()
  self.assertEqual(r.returncode,0,r.stderr);self.assertTrue(self.request()['daemon_running']);self.assertTrue(self.request()['boot_enabled'])
  self.assertEqual(json.loads((self.root/'run/zerotier-startup.json').read_text())['phase'],'complete')
 def test_boot_worker_retries_deployment_lock_contention(self):
  self.installed();self.act('boot',enabled=True);self.act('stop')
  with (self.root/'run/deploy.lock').open('w') as lock:
   fcntl.flock(lock,fcntl.LOCK_EX);timer=threading.Timer(0.7,lambda:fcntl.flock(lock,fcntl.LOCK_UN));timer.start()
   try:r=self.startup()
   finally:timer.join()
  self.assertEqual(r.returncode,0,r.stderr);self.assertTrue(self.request()['daemon_running'])
 def test_disable_during_boot_wait_prevents_late_start(self):
  self.installed();self.act('boot',enabled=True);self.act('stop')
  p=self.root/'config/zerotier.json'
  def disable():v=json.loads(p.read_text());v['boot_enabled']=False;p.write_text(json.dumps(v))
  with (self.root/'run/network-write.lock').open('w') as lock:
   fcntl.flock(lock,fcntl.LOCK_EX);timer=threading.Timer(0.7,disable);timer.start()
   try:r=self.startup()
   finally:timer.join()
  self.assertEqual(r.returncode,0,r.stderr);self.assertFalse(self.request()['daemon_running'])
 def test_persistent_preference_survives_fresh_runtime(self):
  self.installed();self.act('join',network_id=ID);self.act('boot',enabled=True)
  s=self.state();s['services']={};self.state(s)
  for p in (self.root/'run').iterdir():
   if p.is_file():p.unlink()
  self.assertTrue(self.request()['boot_enabled']);self.assertEqual(self.shell('zt_resume').returncode,0);self.assertEqual(self.startup().returncode,0)
  self.assertEqual(self.request()['networks'][0]['id'],ID);self.assertTrue(self.request()['boot_enabled']);self.assertTrue(self.request()['daemon_running'])
 def test_save_reports_failure_if_disk_flush_fails(self):
  self.installed();self.exe('bin/sync','#!/bin/sh\nexit 1\n')
  self.assertFalse(self.act('boot',enabled=True)['success']);self.assertFalse(self.request()['boot_enabled'])
 def test_boot_disabled_does_not_start_or_install_client(self):
  self.assertEqual(self.startup().returncode,0);self.assertFalse(self.request()['installed'])
  self.installed();self.act('stop');self.assertEqual(self.startup().returncode,0);self.assertFalse(self.request()['daemon_running'])
 def test_startup_failure_message_does_not_clear_saved_preference(self):
  self.installed();self.act('boot',enabled=True);self.act('stop')
  (self.root/'run/zerotier-startup.json').write_text('{"phase":"failed","message":"Try Start ZeroTier","updated_at":1}')
  v=self.request();self.assertTrue(v['boot_enabled']);self.assertFalse(v['daemon_running']);self.assertEqual(v['boot_startup']['phase'],'failed')
 def test_exhausted_startup_retries_report_failure_and_retain_preference(self):
  self.installed();self.act('boot',enabled=True);self.act('stop')
  (self.root/'bin/zerotier-one').write_text('binary no longer matches')
  self.exe('bin/sleep','#!/bin/sh\nexit 0\n')
  r=self.startup();self.assertNotEqual(r.returncode,0);v=self.request()
  self.assertTrue(v['boot_enabled']);self.assertFalse(v['daemon_running']);self.assertEqual(v['boot_startup']['phase'],'failed')
 def test_manual_stop_cancels_pending_boot_worker_without_clearing_preference(self):
  self.installed();self.act('boot',enabled=True);self.assertEqual(self.shell('zt_resume').returncode,0)
  self.assertIn('qmi-zerotier-startup',self.state()['services']);self.act('stop')
  self.assertNotIn('qmi-zerotier-startup',self.state()['services']);self.assertTrue(self.request()['boot_enabled']);self.assertFalse(self.request()['daemon_running'])
 def test_changed_local_api_exposure_is_refused(self):
  self.installed();self.act('stop');p=self.root/'state/zerotier/local.conf';v=json.loads(p.read_text());v['settings']['allowManagementFrom']=['0.0.0.0/0'];p.write_text(json.dumps(v));self.assertFalse(self.act('start')['success'])
 def test_overlay_access_uses_owned_input_chains_and_cleanup(self):
  self.installed();self.act('join',network_id=ID);s=self.state();s['networks'][ID].update(status='OK',assignedAddresses=['10.23.4.5/24']);self.state(s)
  # Prevent the real web helper from running in this isolated firewall test.
  (self.root/'service.sh').write_text('#!/bin/sh\nexit 0\n')
  r=self.shell('zt_refresh_access');self.assertEqual(r.returncode,0,r.stderr)
  access=json.loads((self.root/'run/zerotier-access.json').read_text());self.assertEqual([x['address'] for x in access],['10.23.4.5','fd00::1'])
  s=self.state();self.assertTrue(s['chains']['iptables']['jump']);self.assertTrue(s['chains']['ip6tables']['jump']);self.assertTrue(any('39994' in c for c in s['calls'] if c[0]=='iptables'));self.assertFalse(any('mangle' in c or 'TTL' in c or 'HL' in c for c in s['calls']))
  self.assertTrue(self.act('stop')['success']);self.assertFalse(self.state()['chains']['iptables']['exists']);self.assertFalse((self.root/'run/zerotier-access.json').exists())
 def test_unknown_firewall_chain_is_not_flushed(self):
  self.installed();s=self.state();s['chains']['iptables']={'exists':True,'owned':False,'jump':False,'rules':['foreign']};self.state(s)
  self.assertNotEqual(self.shell("zt_interfaces='[]';zt_chain iptables icmp").returncode,0);self.assertEqual(self.state()['chains']['iptables']['rules'],['foreign'])
 def test_web_bind_preserves_lan_tailscale_and_adds_ipv4_ipv6(self):
  self.installed();(self.root/'config/web-ports.json').write_text('{"marker":"QMI-INSEEGO-1","qmanager":80,"stock_entry":8080}')
  (self.root/'run/zerotier-access.json').write_text('[{"family":"inet","address":"10.23.4.5"},{"family":"inet6","address":"fd00::1"}]')
  r=subprocess.run(['sh',str(self.root/'service.sh'),'bind'],text=True,capture_output=True,timeout=15);self.assertEqual(r.returncode,0,r.stderr)
  command=self.state()['web_spec']['instances']['web']['command']
  for address in ['192.168.1.1:80','127.0.0.1:80','100.64.1.2:80','10.23.4.5:80','[fd00::1]:80']:self.assertIn(address,command)

if __name__=='__main__':unittest.main()
