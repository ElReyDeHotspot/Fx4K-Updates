import os,pathlib,subprocess,tempfile,unittest
HELPER=pathlib.Path(__file__).resolve().parents[1]/'runtime/opkg-maintenance-native.sh'
BASE='https://downloads.openwrt.org/releases/23.05.4/'
ARCH='packages/aarch64_cortex-a53/'
class MaintenanceTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.root=pathlib.Path(self.tmp.name)
  for p in ['etc/opkg','usr/bin','qm/state','mock']: (self.root/p).mkdir(parents=True)
  self.dist=self.root/'etc/opkg/distfeeds.conf';self.dist.write_text('')
  p=self.root/'mock/chcon';p.write_text('#!/bin/sh\nexit 0\n');p.chmod(0o755)
  self.env=dict(os.environ,PM_ROOT=str(self.root),QM_ROOT=str(self.root/'qm'),PATH=str(self.root/'mock')+':'+os.environ['PATH'])
 def tearDown(self):self.tmp.cleanup()
 def runsh(self,s):return subprocess.run(['sh','-c','. "$1"; '+s,'sh',str(HELPER)],env=self.env,capture_output=True,text=True)
 def test_rewrites_only_matching_generated_feeds(self):
  old=''.join('src/gz openwrt_'+f+' '+BASE+ARCH+f+'\n' for f in ['base','packages','routing','qticoreprop','nvtlmifios2'])+'src/gz openwrt_core '+BASE+'targets/sdx75/generic/packages\n# keep me\nsrc/gz custom https://example.invalid/feed\n'
  self.dist.write_text(old);r=self.runsh('pm_candidate');self.assertEqual(r.returncode,0,r.stderr)
  self.assertEqual(sum(x.startswith('src/gz openwrt_') for x in r.stdout.splitlines()),3)
  self.assertEqual(r.stdout.count('https://archive.openwrt.org'),3);self.assertIn('src/gz custom https://example.invalid/feed',r.stdout);self.assertIn('# keep me',r.stdout)
 def test_preserves_other_versions_architectures_and_vendor_hosts(self):
  old='src/gz openwrt_base '+BASE.replace('23.05.4','24.10.0')+ARCH+'base\nsrc/gz openwrt_qticore https://vendor.invalid/qticore\n'
  self.dist.write_text(old);self.assertEqual(self.runsh('pm_candidate').stdout,old)
 def test_backup_marker_and_later_manual_choices(self):
  old='src/gz openwrt_base '+BASE+ARCH+'base\n';self.dist.write_text(old)
  r=self.runsh('pm_repair');self.assertEqual(r.returncode,0,r.stderr)
  self.assertEqual((self.root/'qm/state/opkg-feed-backup-v1/distfeeds.conf').read_text(),old)
  self.dist.write_text('# later user choice\n');self.assertEqual(self.runsh('pm_repair').returncode,0);self.assertEqual(self.dist.read_text(),'# later user choice\n')
 def test_refuses_symlink_feed_file(self):
  self.dist.unlink();self.dist.symlink_to(self.root/'foreign');self.assertNotEqual(self.runsh('pm_repair').returncode,0)
 def test_shortcut_is_idempotent_and_preserves_foreign_commands(self):
  p=self.root/'usr/bin/ndt7-client';p.write_text('#!/bin/sh\nexit 0\n');p.chmod(0o755)
  self.assertEqual(self.runsh('pm_speedtest && pm_speedtest').returncode,0)
  link=self.root/'usr/bin/speedtest';self.assertEqual(os.readlink(link),'/usr/bin/ndt7-client');link.unlink();link.write_text('foreign')
  self.assertNotEqual(self.runsh('pm_speedtest').returncode,0);self.assertEqual(link.read_text(),'foreign')
if __name__=='__main__':unittest.main()
