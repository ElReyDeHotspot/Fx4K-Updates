"""Persistent boot identity, bounded records, private ownership and power snapshots."""
import json,os,subprocess,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
class Recorder(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name)
  self.home=self.root/'recorder';self.home.mkdir(mode=0o700);(self.home/'QMI-REBOOT-RECORDER-1').write_text('1\n')
  self.boot=self.root/'boot';self.boot.write_text('00000000-0000-0000-0000-000000000001\n');self.up=self.root/'uptime';self.up.write_text('120.00 40\n')
 def run_engine(self,code):
  return subprocess.run(['sh','-c',f'. "{BASE}/runtime/reboot-recorder-engine.sh";sync(){{ :; }};'+code],env=os.environ|{'RR_BASE':str(self.home),'RR_BOOT_FILE':str(self.boot),'RR_UPTIME_FILE':str(self.up)},text=True,capture_output=True,timeout=10)
 def records(self):return [json.loads(p.read_text()) for p in (self.home/'boots').glob('*/boot.json')]
 def test_first_observation_is_not_called_a_reboot(self):
  r=self.run_engine('rr_boot');self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(self.records()[0]['kind'],'first_observation');self.assertIsNone(self.records()[0]['previous_heartbeat'])
 def test_process_restart_or_usb_loss_is_not_a_router_reboot(self):
  self.assertEqual(self.run_engine('rr_boot;rr_boot').returncode,0);self.assertEqual(len(self.records()),1)
 def test_new_boot_preserves_last_observed_boot_and_uptime(self):
  self.run_engine('rr_boot');self.boot.write_text('00000000-0000-0000-0000-000000000002\n');self.up.write_text('5.1 1\n');self.assertEqual(self.run_engine('rr_boot').returncode,0);v=[x for x in self.records() if x['kind']=='reboot_observed'][0];self.assertEqual(v['previous_heartbeat']['uptime_seconds'],120);self.assertEqual(v['previous_heartbeat']['boot_id'][-1],'1');self.assertIn('Not established',v['cause'])
 def test_rotation_and_boot_retention_are_bounded(self):
  for n in range(1,11):
   self.boot.write_text(f'00000000-0000-0000-0000-{n:012d}\n');self.assertEqual(self.run_engine('rr_boot').returncode,0)
  self.assertEqual(len(self.records()),8)
  self.run_engine('rr_limit=100;for n in 1 2 3 4 5 6 7 8;do rr_event test "A long test event with diagnostic evidence and no secrets";done')
  self.assertLessEqual(len(list(self.home.glob('events.jsonl*'))),4)
 def test_unknown_directory_is_not_adopted(self):
  (self.home/'QMI-REBOOT-RECORDER-1').unlink();self.assertNotEqual(self.run_engine('rr_boot').returncode,0);self.assertFalse((self.home/'boots').exists())
 def test_snapshot_includes_power_and_never_invents_battery_presence(self):
  r=self.run_engine('rr_boot;rr_query(){ case "$1" in is_battery_exists) printf "Battery Exists ? :\\n0";;is_charger_exists) printf "Charger Exists ? :\\n1";;*) printf unavailable;;esac; };rr_snapshot');self.assertEqual(r.returncode,0,r.stderr);v=json.loads((self.home/'heartbeat.json').read_text());self.assertIn('0',v['power']['battery_presence_raw']);self.assertIn('1',v['power']['charger_presence_raw']);self.assertIn('memory',v);self.assertIn('thermal',v)
 def test_events_remain_valid_json_with_quotes_and_newlines(self):
  self.run_engine('rr_event native_event \'watchdog said "timeout"\'');v=json.loads((self.home/'events.jsonl').read_text());self.assertEqual(v['text'],'watchdog said "timeout"');self.assertEqual(v['boot_id'][-1],'1')
 def test_percentage_is_only_exposed_for_a_present_battery(self):
  for presence,capacity,want in [('0','0',None),('1','78',78),('1','0',0),('1','101',None),('unavailable','50',None)]:
   script='rr_query(){ case "$1" in is_battery_exists) printf "Battery Exists ? :\\n'+presence+'";;get_battery_capacity) printf "Battery Capacity :\\n'+capacity+'";;*) printf unavailable;;esac; };rr_snapshot'
   r=self.run_engine(script);self.assertEqual(r.returncode,0,r.stderr);v=json.loads((self.home/'heartbeat.json').read_text());self.assertEqual(v['power']['battery_percent'],want)
 def test_supervisor_restart_policy_uses_native_string_array(self):
  r=self.run_engine('ubus(){ printf "%s" "$4" > "$rr_base/procd.json"; };rr_bootstrap');self.assertEqual(r.returncode,0,r.stderr)
  spec=json.loads((self.home/'procd.json').read_text());self.assertEqual(spec['instances']['events']['respawn'],['3600','5','3']);self.assertEqual(spec['instances']['snapshots']['respawn'],['3600','5','3'])
 def test_own_audit_paths_are_not_mistaken_for_reboot_events(self):
  self.assertNotEqual(self.run_engine('rr_relevant \'audit: logread writing /data/qmi-reboot-recorder/event-stream.fifo\'').returncode,0)
  self.assertEqual(self.run_engine('rr_relevant \'watchdog expired; requesting reboot\'').returncode,0)
if __name__=='__main__':unittest.main()
