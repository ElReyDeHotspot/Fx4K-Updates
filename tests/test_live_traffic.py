# Isolated validation and firewall ownership tests.
import json,os,subprocess,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
class LiveTraffic(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name)
  for d in ['bin','config','state','run','dns','lib']:(self.root/d).mkdir()
  self.mac=self.root/'mac';self.mac.write_text('02:00:00:00:00:ff\n')
  (self.root/'native.sh').write_text(f'QM_ROOT="{self.root}"\nQM_RUN="$QM_ROOT/run"\nPATH="$QM_ROOT/bin:$PATH";export QM_ROOT QM_RUN PATH\numask 077\nnative_identity_guard(){{ [ "${{BAD_DEVICE:-0}}" = 0 ]; }}\n')
  for name in ['live-traffic-native.sh','live-traffic-api.sh','blocklist-worker.sh']:
   s=(BASE/'runtime'/name).read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"').replace('/tmp/dnsmasq.d',str(self.root/'dns')).replace('/sys/class/net/br-lan/address',str(self.mac)).replace('/var/etc/dnsmasq.conf.lan_dns',str(self.root/'vendor.conf')).replace('/etc/init.d/dnsmasq',str(self.root/'bin/dnsmasq-service'))
   (self.root/name).write_text(s)
  self.exe('ubus',"#!/bin/sh\necho '{}'\n");self.exe('ip',"#!/bin/sh\necho '[]'\n");self.exe('chcon','#!/bin/sh\nexit 0\n');self.exe('dnsmasq','#!/bin/sh\n[ "${FAIL_DNS:-0}" = 0 ]\n');self.exe('dnsmasq-service','#!/bin/sh\necho "$*" >> "$QM_ROOT/dns-service-calls"\n')
  tool=r'''#!/usr/bin/env python3
import sys,json,os
from pathlib import Path
r=Path(os.environ['QM_ROOT']);name=Path(sys.argv[0]).name;p=r/(name+'.json');s=json.loads(p.read_text()) if p.exists() else {'FORWARD':[]};a=sys.argv[1:];op=a[0];chain=a[1] if len(a)>1 else ''
with (r/'firewall-calls').open('a') as f:f.write(name+' '+repr(a)+'\n')
if name=='ip6tables' and os.environ.get('FAIL_V6')=='1' and '--mac-source' in a:sys.exit(1)
if op=='-N':
 if chain in s:sys.exit(1)
 s[chain]=[]
elif op=='-S':
 if chain not in s:sys.exit(1)
 print('-N '+chain)
 for rule in s[chain]:print('-A '+chain+' '+' '.join(rule))
elif op=='-C':sys.exit(0 if a[2:] in s.get(chain,[]) else 1)
elif op in ['-A','-I','-R']:
 if chain not in s:sys.exit(1)
 if op=='-A':s[chain].append(a[2:])
 elif op=='-I':s[chain].insert(int(a[2])-1,a[3:])
 else:s[chain][int(a[2])-1]=a[3:]
elif op=='-D':
 if len(a)==3 and a[2].isdigit():s[chain].pop(int(a[2])-1)
 else:
  if a[2:] not in s.get(chain,[]):sys.exit(1)
  s[chain].remove(a[2:])
else:sys.exit(1)
p.write_text(json.dumps(s))
'''
  self.exe('iptables',tool);self.exe('ip6tables',tool)
 def exe(self,name,code):p=self.root/'bin'/name;p.write_text(code);p.chmod(0o755)
 def env(self,**extra):return os.environ|{'QM_ROOT':str(self.root),'QM_RUN':str(self.root/'run'),'PATH':str(self.root/'bin')+':'+os.environ['PATH']}|extra
 def shell(self,code,raw='',**extra):return subprocess.run(['sh','-c',f'. "{self.root}/native.sh";. "$QM_ROOT/live-traffic-native.sh";'+code],input=raw,env=self.env(**extra),capture_output=True,text=True,timeout=15)
 def validate(self,v):return self.shell('lt_block_validate',json.dumps(v))
 def config(self,enabled=True):return {'enabled':enabled,'domains':['example.com'],'devices':[{'mac':'02:00:00:00:00:01','name':'Test'}]}
 def post(self,body,**extra):
  import time
  # Each request gets an isolated job reservation, just as separate UI actions do.
  (self.root/'run/blocklist-job.json').unlink(missing_ok=True)
  (self.root/'network.sh').write_text('net_spawn(){ echo "$*" > "$QM_RUN/spawned"; }\n')
  (self.root/'lib/cgi_base.sh').write_text(Path(os.environ['ESIM_CGI_BASE']).read_text().replace('/data/qmanager-inseego',str(self.root)))
  (self.root/'lib/cgi_auth.sh').write_text("require_auth(){ [ \"$TEST_AUTH\" = 1 ] && return 0;echo '{\"success\":false}';exit 0; }\n")
  raw=json.dumps(body);env=self.env(REQUEST_METHOD='POST',CONTENT_TYPE='application/json',CONTENT_LENGTH=str(len(raw)),HTTP_HOST='router',HTTP_ORIGIN='http://router',TEST_AUTH='1')|extra
  r=subprocess.run(['sh',str(self.root/'live-traffic-api.sh')],input=raw,env=env,capture_output=True,text=True,timeout=15);self.assertIn('{',r.stdout,r.stderr);return json.loads(r.stdout[r.stdout.index('{'):])
 def test_api_auth_origin_confirmation_and_device_guard(self):
  for extra,confirmed in [({'TEST_AUTH':'0'},True),({'HTTP_ORIGIN':'http://foreign.invalid'},True),({'BAD_DEVICE':'1'},True),({},False)]:
   self.assertFalse(self.post({'action':'blocklist','confirmed':confirmed,'blocklist':self.config()},**extra)['success'])
  self.assertFalse((self.root/'firewall-calls').exists());self.assertFalse((self.root/'run/blocklist-pending.json').exists())
 def test_api_stages_only_valid_rules_and_refuses_router_mac(self):
  v=self.config();v['devices'][0]['mac']='02:00:00:00:00:ff';self.assertFalse(self.post({'action':'blocklist','confirmed':True,'blocklist':v})['success'])
  self.assertTrue(self.post({'action':'blocklist','confirmed':True,'blocklist':self.config()})['success']);self.assertTrue((self.root/'run/blocklist-pending.json').exists());self.assertFalse((self.root/'firewall-calls').exists())
 def test_domain_and_mac_validation_and_normalization(self):
  v=self.config();v['domains']=['EXAMPLE.COM.'];r=self.validate(v);self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(json.loads(r.stdout)['domains'],['example.com'])
  for domain in ['example.com\nserver=evil','https://example.com','bad;reboot','*.example.com','-bad.example']:
   v=self.config();v['domains']=[domain];self.assertNotEqual(self.validate(v).returncode,0,domain)
  for mac in ['ff:ff:ff:ff:ff:ff','00:00:00:00:00:00','bad;reboot']:
   v=self.config();v['devices'][0]['mac']=mac;self.assertNotEqual(self.validate(v).returncode,0)
 def test_unknown_dns_file_is_not_overwritten(self):
  p=self.root/'dns/qmanager-blocklist.conf';p.write_text('# foreign\n');r=self.shell('lt_dns_apply \'{"enabled":true,"domains":["example.com"]}\'');self.assertNotEqual(r.returncode,0);self.assertEqual(p.read_text(),'# foreign\n')
 def test_rules_keep_lan_exception_first_and_touch_no_mangle(self):
  r=self.shell('lt_chain iptables \'{}\''.format(json.dumps(self.config())));self.assertEqual(r.returncode,0,r.stderr)
  state=json.loads((self.root/'iptables.json').read_text());active=state['QMI_BLOCK_FWD'][0][-1];self.assertEqual(state[active][0],['-o','br-lan','-j','RETURN']);self.assertIn('DROP',str(state[active][1]));calls=(self.root/'firewall-calls').read_text();self.assertNotIn('mangle',calls);self.assertNotIn('-F',calls)
 def test_foreign_chain_is_never_adopted_or_flushed(self):
  p=self.root/'iptables.json';p.write_text(json.dumps({'FORWARD':[],'QMI_BLOCK_FWD':[['-j','RETURN']]}));r=self.shell('lt_chain iptables \'{}\''.format(json.dumps(self.config())));self.assertNotEqual(r.returncode,0);self.assertNotIn('-F',(self.root/'firewall-calls').read_text())
 def test_disable_removes_only_owned_forward_jump(self):
  self.assertEqual(self.shell('lt_chain iptables \'{}\''.format(json.dumps(self.config()))).returncode,0)
  self.assertEqual(self.shell('lt_chain iptables \'{}\''.format(json.dumps(self.config(False)))).returncode,0)
  self.assertEqual(json.loads((self.root/'iptables.json').read_text())['FORWARD'],[])
 def test_dns_file_has_ipv4_ipv6_and_local_only_for_selected_domains(self):
  r=self.shell('lt_dns_apply \'{}\''.format(json.dumps(self.config())));self.assertEqual(r.returncode,0,r.stderr);s=(self.root/'dns/qmanager-blocklist.conf').read_text();self.assertIn('address=/example.com/0.0.0.0',s);self.assertIn('address=/example.com/::',s);self.assertIn('local=/example.com/',s)
 def test_status_accepts_large_history_without_argument_limit(self):
  (self.root/'run/live-traffic.json').write_text(json.dumps({'rows':[{'name':'example','download':100}]*10000}))
  r=self.shell('lt_status');self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(len(json.loads(r.stdout)['stats']['rows']),10000)
 def test_ipv6_rule_failure_restores_previous_dns_and_forwarding(self):
  previous=self.config(False);previous['domains']=[];previous['devices']=[];(self.root/'config/traffic-blocklist.json').write_text(json.dumps(previous))
  (self.root/'run/blocklist-pending.json').write_text(json.dumps(self.config()))
  r=subprocess.run(['sh',str(self.root/'blocklist-worker.sh')],env=self.env(FAIL_V6='1'),capture_output=True,text=True,timeout=15)
  self.assertNotEqual(r.returncode,0);job=json.loads((self.root/'run/blocklist-job.json').read_text());self.assertEqual(job['phase'],'failed');self.assertIn('restored',job['message']);self.assertNotIn('example.com',(self.root/'dns/qmanager-blocklist.conf').read_text());self.assertEqual(json.loads((self.root/'iptables.json').read_text())['FORWARD'],[])
 def test_no_monitoring_or_blocking_on_missing_preferences(self):
  r=self.shell('lt_status');self.assertEqual(r.returncode,0,r.stderr);v=json.loads(r.stdout);self.assertFalse(v['enabled']);self.assertFalse(v['blocklist']['enabled']);self.assertFalse((self.root/'firewall-calls').exists())
if __name__=='__main__':unittest.main()
