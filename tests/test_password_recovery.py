"""Manual root-only recovery must preserve router configuration and SSH credentials."""
import os,subprocess,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
class PasswordRecovery(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.base=Path(self.tmp.name);self.root=self.base/'qmanager';self.run=self.base/'run'
  for d in [self.root/'config',self.run/'sessions',self.base/'bin']:d.mkdir(parents=True)
  (self.root/'QMI-INSEEGO-1').write_text('1\n');self.auth=self.root/'config/auth.json';self.auth.write_text('private-web-password-fixture')
  self.token=self.run/'sessions'/('a'*64);self.token.write_text('1');(self.run/'auth-attempts.json').write_text('locked')
  self.other=self.root/'config/firmware-ota.json';self.other.write_text('{"desired_block":true}');self.shadow=self.base/'shadow';self.shadow.write_text('private-ssh-password-fixture')
  (self.base/'bin/id').write_text('#!/bin/sh\nprintf "%s\\n" "${TEST_UID:-0}"\n');(self.base/'bin/id').chmod(0o755)
  src=(BASE/'runtime/bin/qmanager_reset_password').read_text().replace('root=/data/qmanager-inseego',f'root="{self.root}"').replace('run=/var/run/qmanager-inseego',f'run="{self.run}"').replace('PATH=/usr/sbin:/usr/bin:/sbin:/bin',f'PATH="{self.base}/bin:/usr/sbin:/usr/bin:/sbin:/bin"')
  self.script=self.base/'reset';self.script.write_text(src)
 def invoke(self,answer='yes',**extra):return subprocess.run(['sh',str(self.script)],input=answer+'\n',capture_output=True,text=True,timeout=10,env=os.environ|extra)
 def test_cancel_keeps_password_sessions_and_lockout(self):
  self.assertEqual(self.invoke('no').returncode,0);self.assertTrue(self.auth.exists());self.assertTrue(self.token.exists());self.assertTrue((self.run/'auth-attempts.json').exists())
 def test_confirm_invalidates_web_login_only(self):
  r=self.invoke();self.assertEqual(r.returncode,0,r.stderr);self.assertFalse(self.auth.exists());self.assertFalse(self.token.exists());self.assertFalse((self.run/'auth-attempts.json').exists());self.assertEqual(self.other.read_text(),'{"desired_block":true}');self.assertEqual(self.shadow.read_text(),'private-ssh-password-fixture');self.assertTrue((self.run/'auth-attempts.lock').exists())
 def test_nonroot_is_refused_before_changes(self):
  self.assertNotEqual(self.invoke(TEST_UID='1000').returncode,0);self.assertTrue(self.auth.exists());self.assertTrue(self.token.exists())
 def test_symlink_password_does_not_touch_target(self):
  self.auth.unlink();self.auth.symlink_to(self.shadow);self.assertNotEqual(self.invoke().returncode,0);self.assertEqual(self.shadow.read_text(),'private-ssh-password-fixture');self.assertTrue(self.token.exists())
 def test_unknown_session_is_refused_before_any_deletion(self):
  (self.run/'sessions/unknown').write_text('preserve');self.assertNotEqual(self.invoke().returncode,0);self.assertTrue(self.auth.exists());self.assertTrue(self.token.exists())
 def test_missing_password_reports_setup_without_other_changes(self):
  self.auth.unlink();r=self.invoke();self.assertEqual(r.returncode,0);self.assertIn('No QManager web password',r.stdout);self.assertTrue(self.token.exists())
if __name__=='__main__':unittest.main()
