"""Updater transactions with no stat, no registered service, and rollback.

Runs in a temporary Linux fixture. It never changes system stat, opkg or ubus.
A host-stat wrapper substitutes for the pinned ARM64 IPK payload.
"""
import hashlib,io,json,os,shutil,subprocess,tarfile,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
def archive(files):
 out=io.BytesIO()
 with tarfile.open(fileobj=out,mode='w:gz') as t:
  for name,data,mode in files:
   m=tarfile.TarInfo(name);m.size=len(data);m.mode=mode;t.addfile(m,io.BytesIO(data))
 return out.getvalue()
def sha(b):return hashlib.sha256(b).hexdigest()
class Prerequisites(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.base=Path(self.tmp.name);self.root=self.base/'root';self.run=self.base/'run';self.tools=self.base/'tools'
  for p in [self.root/'bin',self.root/'state',self.root/'config',self.root/'dependencies',self.run,self.tools,self.base/'jobs',self.base/'bundle']:p.mkdir(parents=True,exist_ok=True)
  for cmd in ['sh','grep','tr','flock','mkdir','awk','sha256sum','df','mktemp','cp','mv','rm','tar','gzip','sed','dirname','chmod','touch','jq','sync']:
   path=shutil.which(cmd);self.assertTrue(path,cmd);(self.tools/cmd).symlink_to(path)
  self.exe('tools/sleep','#!/bin/sh\nexit 0\n');self.exe('tools/wget','#!/bin/sh\necho QMI-INSEEGO-1\n');self.exe('tools/read_atcmd','#!/bin/sh\nprintf "Model: FX4210\\nRevision: 2.27.1 SVN 7\\n"\n')
  self.exe('tools/ubus',r'''#!/usr/bin/python3
import os,sys,json
from pathlib import Path
p=Path(os.environ['TEST_WORK'])/'bus.json';s=json.loads(p.read_text());s['calls'].append(sys.argv[1:]);action=sys.argv[3]
if os.environ.get('FAIL_BUS')=='1':p.write_text(json.dumps(s));sys.exit(1)
if action=='list':print(json.dumps({'qmanager-inseego':{'instances':{'web':{'running':True},'native':{'running':True}}}} if s['present'] else {}))
if action=='delete':
 if not s['present']:print('Command failed: Not found',file=sys.stderr);p.write_text(json.dumps(s));sys.exit(4)
 s['present']=False
if action=='set':s['present']=True
p.write_text(json.dumps(s))
''')
  (self.base/'bus.json').write_text(json.dumps({'present':True,'calls':[]}))
  (self.root/'QMI-INSEEGO-1').write_text('1\n');(self.root/'config/auth.json').write_text('{"fixture":"keep"}\n');(self.root/'state/fx4k-release').write_text('0.1.35+inseego.45-2 '+'a'*64+'\n');(self.root/'sample.txt').write_text('original')
  self.old_service='''#!/bin/sh
[ "$(stat -c %u "$TEST_WORK/run")" = 0 ] || exit 1
case "$1" in stop) ubus call service delete '{"name":"qmanager-inseego"}';;bind) ubus call service set '{"name":"qmanager-inseego"}';;esac
'''
  (self.root/'service.sh').write_text(self.old_service)
  self.new_service=self.old_service.replace('case "$1"', '[ "${FAIL_BIND:-0}:$1" != 1:bind ] || exit 1\ncase "$1"')
  delta=archive([('./service.sh',self.new_service.encode(),0o700),('./sample.txt',b'changed',0o644)]);(self.base/'bundle/incoming.tar.gz').write_bytes(delta)
  stat=('#!/bin/sh\nexec '+shutil.which('stat')+' \"$@\"\n').encode();data=archive([('./usr/libexec/stat-coreutils',stat,0o755)]);pkg=archive([('./data.tar.gz',data,0o644)]);self.pkg=self.root/'dependencies/coreutils-stat_9.3-1_aarch64_cortex-a53.ipk';self.pkg.write_bytes(pkg)
  source=(BASE/'apply-qmanager.sh').read_text().replace('PATH=/opt/nvtl/bin:/usr/sbin:/usr/bin:/sbin:/bin','PATH='+str(self.tools)).replace('root=/data/qmanager-inseego','root='+str(self.root)).replace('run=/var/run/qmanager-inseego','run='+str(self.run)).replace('/opt/nvtl/bin/read_atcmd',str(self.tools/'read_atcmd')).replace('/data/.fx4k-update.',str(self.base/'jobs/.fx4k-update.')).replace('/data/.fx4k-updates/incoming.tar.gz',str(self.base/'bundle/incoming.tar.gz')).replace('df -Pk /data','df -Pk "$root"')
  for k,v in {'@VERSION@':'0.1.35+inseego.45-3','@SHA@':'b'*64,'@SIZE@':'1024','@PREVIOUS@':'0.1.35+inseego.45-2 '+'a'*64,'@DELTA@':sha(delta),'d092e248cede33290fa7cc18d1137a83ab56d6b8f249f573ab8f6b0a43f9c9ae':sha(pkg),'06d53f3a1470a66560f89775dbb01d3ad8204bc6aa320001777f319b07557205':sha(stat)}.items():source=source.replace(k,v)
  (self.base/'apply.sh').write_text(source)
 def exe(self,path,text):p=self.base/path;p.write_text(text);p.chmod(0o700)
 def apply(self,**extra):return subprocess.run(['/bin/sh',str(self.base/'apply.sh')],env={**os.environ,'TEST_WORK':str(self.base),**extra},capture_output=True,text=True)
 def bus(self):return json.loads((self.base/'bus.json').read_text())
 def test_missing_stat_and_absent_service_update_succeeds(self):
  (self.base/'bus.json').write_text('{"present":false,"calls":[]}');r=self.apply();self.assertEqual(r.returncode,0,r.stdout+r.stderr);self.assertIn('already stopped',r.stdout);self.assertTrue((self.root/'bin/stat').is_file());self.assertEqual((self.root/'sample.txt').read_text(),'changed');self.assertTrue((self.root/'state/fx4k-release').read_text().startswith('0.1.35+inseego.45-3 '));self.assertFalse(any(c[2]=='delete' for c in self.bus()['calls']))
 def test_missing_stat_with_existing_service_stops_and_restarts(self):
  r=self.apply();self.assertEqual(r.returncode,0,r.stdout+r.stderr);self.assertTrue(any(c[2]=='delete' for c in self.bus()['calls']));self.assertTrue(self.bus()['present'])
 def test_rollback_keeps_required_stat_for_predecessor(self):
  r=self.apply(FAIL_BIND='1');self.assertNotEqual(r.returncode,0);self.assertIn('Rollback success: 1',r.stderr);self.assertEqual((self.root/'sample.txt').read_text(),'original');self.assertEqual((self.root/'service.sh').read_text(),self.old_service);self.assertTrue((self.root/'bin/stat').is_file());self.assertTrue(self.bus()['present']);self.assertTrue((self.root/'state/fx4k-release').read_text().startswith('0.1.35+inseego.45-2 '))
 def test_corrupt_dependency_fails_before_service_stop_or_file_changes(self):
  self.pkg.write_bytes(b'bad');r=self.apply();self.assertNotEqual(r.returncode,0);self.assertIn('prerequisite checksum failed',r.stderr);self.assertEqual(self.bus()['calls'],[]);self.assertEqual((self.root/'sample.txt').read_text(),'original');self.assertFalse((self.root/'bin/stat').exists())
 def test_missing_dependency_does_not_affect_working_system_stat(self):
  (self.tools/'stat').symlink_to(shutil.which('stat'));self.pkg.unlink();r=self.apply();self.assertEqual(r.returncode,0,r.stdout+r.stderr);self.assertFalse((self.root/'bin/stat').exists())
 def test_foreign_stat_symlink_is_not_overwritten(self):
  (self.root/'bin/stat').symlink_to('/does-not-exist');r=self.apply();self.assertNotEqual(r.returncode,0);self.assertIn('existing application stat tool is unusable',r.stderr);self.assertTrue((self.root/'bin/stat').is_symlink());self.assertEqual(self.bus()['calls'],[])
 def test_bus_failure_preserves_runtime_and_release(self):
  r=self.apply(FAIL_BUS='1');self.assertNotEqual(r.returncode,0);self.assertEqual((self.root/'sample.txt').read_text(),'original');self.assertTrue((self.root/'state/fx4k-release').read_text().startswith('0.1.35+inseego.45-2 '))
 def test_non_root_runtime_owner_is_rejected(self):
  os.chown(self.run,65534,65534);r=self.apply();self.assertNotEqual(r.returncode,0);self.assertIn('cannot verify the runtime directory owner',r.stderr);self.assertFalse((self.root/'bin/stat').exists());self.assertEqual(self.bus()['calls'],[])
 def test_real_service_stop_is_idempotent_and_bus_failure_fails_closed(self):
  (self.tools/'stat').symlink_to(shutil.which('stat'));(self.base/'bus.json').write_text('{"present":false,"calls":[]}');native=self.base/'native.sh';native.write_text('PATH="'+str(self.tools)+'";export PATH\n')
  s=(BASE/'runtime/service.sh').read_text().replace('. /data/qmanager-inseego/native.sh','. "'+str(native)+'"');p=self.base/'service.sh';p.write_text(s)
  env={**os.environ,'TEST_WORK':str(self.base)};r=subprocess.run(['/bin/sh',str(p),'stop'],env=env,capture_output=True,text=True);self.assertEqual(r.returncode,0,r.stderr);self.assertFalse(any(c[2]=='delete' for c in self.bus()['calls']))
  r=subprocess.run(['/bin/sh',str(p),'stop'],env={**env,'FAIL_BUS':'1'},capture_output=True,text=True);self.assertNotEqual(r.returncode,0)
if __name__=='__main__':unittest.main()
