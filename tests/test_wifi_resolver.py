"""Kernel integration: private proxy DNS survives host atomic resolver replacement.
Run as root on Linux with mount namespaces, a C compiler and libcrypto.so.3.
"""
import json,os,selectors,shutil,subprocess,tempfile,unittest
from pathlib import Path
SOURCE=Path(__file__).resolve().parents[1]/'runtime/wifi-psk.c'
class PrivateResolver(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  if not shutil.which('cc') or os.geteuid()!=0:raise unittest.SkipTest('requires root and cc')
  if subprocess.run(['unshare','-m','true'],capture_output=True).returncode:raise unittest.SkipTest('mount namespaces unavailable')
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name);self.directory=self.root/'resolv.conf.d';self.directory.mkdir();self.host=self.directory/'resolv.conf.auto';self.host.write_text('nameserver 192.0.2.53\n');self.link=self.root/'resolv.conf';self.link.symlink_to(self.host);self.private=self.root/'wifi-dns';self.private.write_text('nameserver 198.51.100.53\noptions timeout:2 attempts:2\n');self.stub=self.root/'proxy-stub'
  self.stub.write_text('#!/usr/bin/python3\nimport json,os,sys\nfrom pathlib import Path\np=Path(os.environ["RESOLVER_LINK"])\nprint(json.dumps({"before":p.read_text()}),flush=True)\nsys.stdin.readline()\nprint(json.dumps({"after":p.read_text()}),flush=True)\n');self.stub.chmod(0o700);self.binary=self.root/'helper'
  subprocess.run(['cc','-O2',f'-DQM_RESOLV_LINK="{self.link}"',f'-DQM_RESOLV_DIR="{self.directory}"',f'-DQM_RESOLV_FILE="{self.host}"',f'-DQM_TINYPROXY="{self.stub}"',str(SOURCE),'-Wl,-l:libcrypto.so.3','-o',str(self.binary)],capture_output=True,check=True)
 def test_atomic_replacements_leave_private_dns_intact(self):
  p=subprocess.Popen([str(self.binary),'--proxy',str(self.private),'unused-test-config'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,env=dict(os.environ,RESOLVER_LINK=str(self.link)))
  self.addCleanup(lambda:p.poll() is None and p.kill())
  sel=selectors.DefaultSelector();self.addCleanup(sel.close);sel.register(p.stdout,selectors.EVENT_READ);self.assertTrue(sel.select(5),'proxy failed to start');before=p.stdout.readline();self.assertEqual(json.loads(before)['before'],self.private.read_text())
  for content in ['','nameserver 203.0.113.53\n','nameserver 192.0.2.30\n']:
   replacement=self.root/'host-replacement';replacement.write_text(content);os.replace(replacement,self.host)
  out,err=p.communicate(b'continue\n',timeout=5);self.assertEqual(p.returncode,0,err.decode());self.assertEqual(json.loads(out)['after'],self.private.read_text());self.assertEqual(self.link.read_text(),'nameserver 192.0.2.30\n')
 def test_unexpected_resolver_target_fails_closed(self):
  self.link.unlink();other=self.root/'other-dns';other.write_text('nameserver 192.0.2.1\n');self.link.symlink_to(other)
  p=subprocess.run([str(self.binary),'--proxy',str(self.private),'unused-test-config'],capture_output=True)
  self.assertEqual(p.returncode,3);self.assertEqual(self.host.read_text(),'nameserver 192.0.2.53\n');self.assertEqual(other.read_text(),'nameserver 192.0.2.1\n')
if __name__=='__main__':unittest.main()
