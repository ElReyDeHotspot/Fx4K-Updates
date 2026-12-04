"""Owned firewall and read-only status tests for the SSH terminal adapter."""
import json,os,subprocess,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
class SSHWebAdapter(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name)
  for d in ['bin','run','lib']:(self.root/d).mkdir()
  (self.root/'native.sh').write_text(f'QM_ROOT="{self.root}"\nQM_RUN="$QM_ROOT/run"\nPATH="$QM_ROOT/bin:$PATH";export QM_ROOT QM_RUN PATH\numask 077\n')
  (self.root/'ssh-web-native.sh').write_text((BASE/'runtime/ssh-web-native.sh').read_text())
  p=BASE/'runtime/www/cgi-bin/quecmanager/system/ssh_terminal.sh';(self.root/'api.sh').write_text(p.read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"'))
  self.assertTrue(os.environ.get('ESIM_CGI_BASE'));(self.root/'lib/cgi_base.sh').write_text(Path(os.environ['ESIM_CGI_BASE']).read_text().replace('/data/qmanager-inseego',str(self.root)))
  (self.root/'lib/cgi_auth.sh').write_text('require_auth(){ [ "${TEST_AUTH:-0}" = 1 ] && return 0;echo \'{"success":false}\';exit 0; }\n')
  self.state({'chains':{},'calls':[]})
  self.exe('ctl',r'''#!/usr/bin/env python3
import json,os,sys
from pathlib import Path
r=Path(os.environ['QM_ROOT']);p=r/'fixture.json';s=json.loads(p.read_text());kind=sys.argv[1];a=sys.argv[2:];s['calls'].append([kind,*a])
def done(rc=0):p.write_text(json.dumps(s));sys.exit(rc)
if kind in ['iptables','ip6tables']:
 c=s['chains'].setdefault(kind,{'exists':False,'jump':False,'rules':[]});op=a[0];chain=a[1]
 if op=='-S':
  if not c['exists']:done(1)
  print('-N QMI_SSHWEB_IN');print('\n'.join('-A QMI_SSHWEB_IN '+' '.join(x) for x in c['rules']));done()
 if op=='-C':done(0 if (c['jump'] if chain=='INPUT' else a[2:] in c['rules']) else 1)
 if op=='-N':c['exists']=True
 elif op=='-A':c['rules'].append(a[2:])
 elif op=='-I':
  if chain=='INPUT':c['jump']=True
  else:c['rules'].insert(0,a[3:])
 elif op=='-D':
  if chain=='INPUT':c['jump']=False
  else:c['rules'].pop(int(a[2])-1)
 elif op=='-X':c['exists']=False
 else:raise RuntimeError(a)
 done()
if kind=='uci':print(os.environ.get('SSH_PORT','22'));done()
if kind=='ip':print('2: br-lan inet 192.168.1.1/24 scope global br-lan');done()
if kind=='ubus':print('{"qmanager-inseego":{"instances":{"sshweb":{"running":true}}}}');done()
if kind=='curl':print('QMI-SSH-WEB-1');done()
if kind=='pidof':print('100');done()
raise RuntimeError(kind)
''')
  for name in ['iptables','ip6tables','uci','ip','ubus','curl','pidof']:self.exe(name,f'#!/bin/sh\nexec "$QM_ROOT/bin/ctl" {name} "$@"\n')
 def exe(self,name,text):p=self.root/'bin'/name;p.write_text(text);p.chmod(0o755)
 def state(self,value=None):
  p=self.root/'fixture.json'
  if value is not None:p.write_text(json.dumps(value))
  return json.loads(p.read_text())
 def shell(self,code,**env):return subprocess.run(['sh','-c',f'. "{self.root}/native.sh";. "$QM_ROOT/ssh-web-native.sh";'+code],env=os.environ|env,text=True,capture_output=True,timeout=10)
 def test_rules_are_interface_scoped_input_only(self):
  r=self.shell('sshgw_rules \'["br-lan","qmi-ts0","ztabc123"]\'');self.assertEqual(r.returncode,0,r.stderr)
  s=self.state()
  for c in s['chains'].values():
   self.assertTrue(c['jump']);self.assertEqual(len(c['rules']),4);self.assertEqual(c['rules'][-1],['-m','comment','--comment','QMI-INSEEGO-SSH-WEB-1','-j','RETURN'])
   for rule in c['rules'][:-1]:self.assertIn('222',rule);self.assertIn('tcp',rule);self.assertNotIn('22',rule)
  self.assertFalse(any('mangle' in c or 'TTL' in c or 'HL' in c or '-F' in c for c in s['calls']))
 def test_idempotence_and_interface_replacement_keep_marker(self):
  self.assertEqual(self.shell('sshgw_rules \'["br-lan"]\'').returncode,0);first=self.state()['chains'];self.assertEqual(self.shell('sshgw_rules \'["br-lan"]\'').returncode,0);self.assertEqual(self.state()['chains'],first)
  self.assertEqual(self.shell('sshgw_rules \'["br-lan","ztabc123"]\'').returncode,0);self.assertEqual(len(self.state()['chains']['iptables']['rules']),3)
 def test_foreign_chain_is_never_adopted_even_with_old_cache(self):
  s=self.state();s['chains']['iptables']={'exists':True,'jump':True,'rules':[['-j','DROP']]};self.state(s);(self.root/'run/ssh-web-firewall.json').write_text('["br-lan"]\n')
  self.assertNotEqual(self.shell('sshgw_rules \'["br-lan"]\'').returncode,0);self.assertEqual(self.state()['chains']['iptables']['rules'],[['-j','DROP']])
 def test_port_values_are_bounded_and_not_shell_text(self):
  for value,expected in [('2222','2222'),('bad;touch /tmp/x','22'),('0','22'),('65536','22')]:self.assertEqual(self.shell('sshgw_ssh_port',SSH_PORT=value).stdout,expected)
 def test_status_is_authenticated_and_read_only(self):
  for method,auth,success in [('GET','1',True),('GET','0',False),('POST','1',False)]:
   r=subprocess.run(['sh',str(self.root/'api.sh')],env=os.environ|{'REQUEST_METHOD':method,'TEST_AUTH':auth},text=True,capture_output=True,timeout=10);value=json.loads(r.stdout[r.stdout.index('{'):]);self.assertEqual(value['success'],success)
   if success:self.assertEqual(value['gateway_port'],222);self.assertEqual(value['ssh_port'],22);self.assertTrue(value['gateway_running'])
  self.assertFalse(self.state()['chains'])
if __name__=='__main__':unittest.main()
