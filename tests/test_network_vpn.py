"""Isolated auth, secret lifecycle, DNS recovery and WARP adapter tests.

Uses fake procd/wgcf; never contacts Cloudflare or accepts real service terms.
NET_CONTROL_TEST_BIN must point to the host Linux helper compiled from tools/net-control.
"""
import hashlib,json,os,shutil,subprocess,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
class NetworkVPN(unittest.TestCase):
 def setUp(self):
  self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup);self.root=Path(self.temp.name)
  for d in ['bin','state','config','run','lib']:(self.root/d).mkdir()
  for name in ['dns-native.sh','dns-api.sh','dns-worker.sh','wireguard-native.sh','wireguard-api.sh','wireguard-worker.sh','wireguard-resume.sh']:
   s=(BASE/'runtime'/name).read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"')
   if name.endswith(('api.sh','worker.sh','resume.sh')):s=s.replace('. "$QM_ROOT/wireguard-native.sh"','. "$QM_ROOT/wireguard-native.sh"\n. "$QM_ROOT/overrides.sh"').replace('. "$QM_ROOT/dns-native.sh"','. "$QM_ROOT/dns-native.sh"\n. "$QM_ROOT/overrides.sh"')
   (self.root/name).write_text(s)
  (self.root/'native.sh').write_text(f'QM_ROOT="{self.root}"\nQM_RUN="$QM_ROOT/run"\nexport QM_ROOT QM_RUN\nPATH="$QM_ROOT/bin:$PATH";export PATH\numask 077\nnative_identity_guard(){{ return 0; }}\n')
  (self.root/'network.sh').write_text('net_spawn(){ printf "%s\\n" "$1" > "$QM_RUN/spawned"; }\n')
  (self.root/'overrides.sh').write_text('''nd_capable(){ return 0; }
wg_capable(){ return 0; }
nd_monitor(){ return 0; }
nd_apply(){ printf '%s\\n' "$1" >> "$QM_RUN/dns-attempts";[ ! -f "$QM_RUN/fail-dns" ] || [ "$(printf '%s' "$1"|jq -r .mode)" = carrier ]; }
''')
  (self.root/'lib/cgi_base.sh').write_text((BASE/'runtime/lib/cgi_base.sh').read_text().replace('/data/qmanager-inseego',str(self.root)))
  (self.root/'lib/cgi_auth.sh').write_text('require_auth(){ [ "${TEST_AUTH:-0}" = 1 ] && return 0;printf "Status: 401 Unauthorized\\n";cgi_headers;echo \'{"success":false}\';exit 0; }\n')
  self.exe('bin/ubus','#!/bin/sh\necho "{}"\n')
  shutil.copyfile(os.environ['NET_CONTROL_TEST_BIN'],self.root/'bin/net-control');(self.root/'bin/net-control').chmod(0o700)
  self.home=self.root/'state/wireguard';self.home.mkdir();(self.home/'owner').write_text('QMI-WIREGUARD-1\n')
  self.tools=self.root/'state/wireguard-tools';(self.tools/'bin').mkdir(parents=True);(self.tools/'owner').write_text('QMI-WIREGUARD-1\n')
  self.exe('state/wireguard-tools/bin/wireguard-go','#!/bin/sh\nexit 0\n')
  self.exe('state/wireguard-tools/bin/wgcf',r'''#!/usr/bin/env python3
import os,sys,pathlib,json
a=sys.argv[1:];account=pathlib.Path(a[a.index('--config')+1]);root=account.parents[2];action=a[2]
if action=='register':account.write_text('test-account-secret')
if action=='update':
 (root/'run/license-capture.json').write_text(json.dumps({'args':a,'license':os.environ.get('WGCF_LICENSE_KEY')}))
 account.write_text('updated-test-account-secret')
if action=='generate':pathlib.Path(a[a.index('--profile')+1]).write_text((root/'seed.conf').read_text())
print('PRIVATE-LOG-MUST-BE-DELETED',file=sys.stderr)
''')
  meta={'binaries':{n:hashlib.sha256((self.tools/'bin'/n).read_bytes()).hexdigest() for n in ['wireguard-go','wgcf']}}
  (self.root/'wireguard.json').write_text(json.dumps(meta))
  p={'name':'Fixture','role':'server','private_key':'','addresses':['10.77.0.1/24'],'dns':[],'mtu':1280,'listen_port':51820,'peers':[],'routing':'lan','client_routes':[]}
  p=self.helper('profile-new-server',p);p=self.helper('profile-add-peer',{'profile':p,'name':'Client','public_key':'','allowed_ips':[],'preshared_key':''});self.profile=p
  (self.home/'1.json').write_text(json.dumps(p))
  p={**p,'role':'client','name':'Fixture client','peers':[{**p['peers'][0],'allowed_ips':['0.0.0.0/0'],'endpoint':'vpn.example.com:51820'}]}
  (self.root/'seed.conf').write_text(self.helper('profile-export',p)['config'])
 def exe(self,name,text):p=self.root/name;p.write_text(text);p.chmod(0o700)
 def helper(self,action,value):
  r=subprocess.run([str(self.root/'bin/net-control'),action],input=json.dumps(value),text=True,capture_output=True);self.assertEqual(r.returncode,0,r.stderr);return json.loads(r.stdout)
 def api(self,body=None,auth=True,origin='http://router',endpoint='wireguard'):
  raw=json.dumps(body) if body is not None else '';env={**os.environ,'TEST_AUTH':str(int(auth)),'REQUEST_METHOD':'POST' if body is not None else 'GET','HTTP_HOST':'router','HTTP_ORIGIN':origin,'CONTENT_LENGTH':str(len(raw.encode())),'SCRIPT_NAME':'/cgi-bin/quecmanager/vpn/wireguard.sh' if endpoint=='wireguard' else '/cgi-bin/quecmanager/network/manual_dns.sh'}
  r=subprocess.run(['/bin/sh',str(self.root/f'{endpoint}-api.sh')],input=raw,text=True,capture_output=True,env=env);self.assertEqual(r.returncode,0,r.stderr);return json.loads(r.stdout.split('\n\n',1)[1])
 def worker(self,body,kind='wireguard'):
  (self.root/f'run/{"wireguard" if kind=="wireguard" else "manual-dns"}-pending.json').write_text(json.dumps(body));r=subprocess.run(['/bin/sh',str(self.root/f'{kind}-worker.sh')],capture_output=True,text=True);job=json.loads((self.root/f'run/{"wireguard" if kind=="wireguard" else "manual-dns"}-job.json').read_text());return r,job
 def test_auth_origin_confirmation_and_terms(self):
  self.assertFalse(self.api(auth=False)['success'])
  self.assertFalse(self.api({'action':'install','confirmed':True},origin='http://evil')['success'])
  self.assertFalse(self.api({'action':'remove','slot':1})['success'])
  self.assertFalse(self.api({'action':'register_warp','confirmed':True})['success'])
  self.assertFalse((self.root/'run/wireguard-pending.json').exists())
 def test_status_redacts_all_private_keys(self):
  d=self.api();raw=json.dumps(d);self.assertTrue(d['installed']);self.assertEqual(len(d['profiles']),1)
  self.assertNotIn(self.profile['private_key'],raw);self.assertNotIn(self.profile['peers'][0]['client_private_key'],raw);self.assertNotIn('client_private_key',raw)
 def test_export_is_explicit_and_authenticated(self):
  d=self.api({'action':'export','slot':1,'confirmed':True});self.assertIn(self.profile['private_key'],d['config']);self.assertFalse(self.api({'action':'export','slot':1,'confirmed':True},auth=False)['success'])
 def test_profile_import_rejects_hooks_and_cleans_pending(self):
  r,job=self.worker({'action':'import','name':'Bad','role':'client','config':'[Interface]\nPostUp = touch /tmp/unsafe','routing':'lan','use_dns':False,'boot':False,'kill_switch':False});self.assertNotEqual(r.returncode,0);self.assertEqual(job['phase'],'failed');self.assertFalse((self.root/'run/wireguard-pending.json').exists())
 def test_large_import_body_accepted_only_on_vpn_endpoint(self):
  body={'action':'import','name':'Large','role':'client','config':'# comment\n'*600,'routing':'lan','use_dns':False,'boot':False,'kill_switch':False,'confirmed':True}
  self.assertTrue(self.api(body)['success']);self.assertEqual((self.root/'run/wireguard-pending.json').stat().st_mode&0o777,0o600)
 def test_fake_warp_registration_and_license_secret_lifecycle(self):
  r,job=self.worker({'action':'register_warp','tos_accepted':True});self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(job['phase'],'complete');self.assertTrue((self.home/'account.toml').exists());self.assertEqual((self.home/'account.toml').stat().st_mode&0o777,0o600)
  license='fixture-existing-license';r,job=self.worker({'action':'license_warp','license':license});self.assertEqual(r.returncode,0,r.stderr);capture=json.loads((self.root/'run/license-capture.json').read_text());self.assertEqual(capture['license'],license);self.assertNotIn(license,' '.join(capture['args']));self.assertNotIn(license,json.dumps(job));self.assertNotIn(license,r.stdout+r.stderr)
  for name in ['wireguard-pending.json','wgcf-command.log','wgcf-generated.conf']:self.assertFalse((self.root/'run'/name).exists())
  self.assertNotIn('plus',json.dumps(self.api()))
 def test_active_warp_license_change_refused_before_provider_call(self):
  (self.home/'account.toml').write_text('fake-account');(self.home/'account-profile.json').write_text('{"slot":1}');(self.root/'run/wireguard-wanted-1').touch();(self.root/'run/wireguard-wanted-1').write_text('1')
  r,job=self.worker({'action':'license_warp','license':'fixture-license'});self.assertNotEqual(r.returncode,0);self.assertIn('Stop',job['message']);self.assertFalse((self.root/'run/license-capture.json').exists())
 def test_dns_api_presets_and_confirmed_mutation(self):
  self.assertFalse(self.api({'action':'apply','config':{'mode':'google'}},endpoint='dns')['success'])
  d=self.api({'action':'apply','config':{'mode':'google','redirect':True},'confirmed':True},endpoint='dns');self.assertTrue(d['success']);pending=json.loads((self.root/'run/manual-dns-pending.json').read_text());self.assertEqual(pending['ipv4'],['8.8.8.8','8.8.4.4'])
 def test_dns_failure_restores_previous_and_does_not_save(self):
  (self.root/'run/fail-dns').touch();r,job=self.worker({'mode':'google','redirect':True},kind='dns');self.assertNotEqual(r.returncode,0);self.assertIn('restored',job['message']);attempts=[json.loads(x) for x in (self.root/'run/dns-attempts').read_text().splitlines()];self.assertEqual([p['mode'] for p in attempts],['google','carrier']);self.assertFalse((self.root/'config/manual-dns.json').exists())
 def test_dns_success_is_durable(self):
  r,job=self.worker({'mode':'quad9','redirect':True},kind='dns');self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(job['phase'],'complete');p=self.root/'config/manual-dns.json';self.assertEqual(json.loads(p.read_text())['ipv4'],['9.9.9.9','149.112.112.112']);self.assertEqual(p.stat().st_mode&0o777,0o600)
 def test_boot_retries_and_preserves_saved_preference(self):
  self.profile['boot']=True;(self.home/'1.json').write_text(json.dumps(self.profile));self.exe('bin/sleep','#!/bin/sh\n/bin/sleep 0.01\n')
  with (self.root/'overrides.sh').open('a') as f:f.write('wg_start(){ n=$(cat "$QM_RUN/tries" 2>/dev/null || echo 0);n=$((n+1));echo "$n" > "$QM_RUN/tries";[ "$n" -ge 3 ]; }\n')
  r=subprocess.run(['/bin/sh',str(self.root/'wireguard-resume.sh'),'boot'],capture_output=True,text=True);self.assertEqual(r.returncode,0,r.stderr);self.assertEqual((self.root/'run/tries').read_text().strip(),'3');self.assertTrue(json.loads((self.home/'1.json').read_text())['boot']);self.assertTrue((self.root/'run/wireguard-resumed-1').exists())
 def test_manual_stop_cancels_pending_boot_resume(self):
  self.profile['boot']=True;(self.home/'1.json').write_text(json.dumps(self.profile));self.exe('bin/sleep','#!/bin/sh\n/bin/sleep 0.01\n')
  with (self.root/'overrides.sh').open('a') as f:f.write('wg_start(){ touch "$QM_RUN/unwanted-start"; }\n')
  self.assertTrue(self.api({'action':'stop','slot':1,'confirmed':True})['success']);r=subprocess.run(['/bin/sh',str(self.root/'wireguard-resume.sh'),'boot'],capture_output=True,text=True);self.assertEqual(r.returncode,0,r.stderr);self.assertFalse((self.root/'run/unwanted-start').exists());self.assertTrue(json.loads((self.home/'1.json').read_text())['boot'])
if __name__=='__main__':unittest.main()
