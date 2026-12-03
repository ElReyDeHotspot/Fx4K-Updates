"""SIM selection against fake firmware; never changes a real SIM."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[1] / 'runtime/sim-native.sh'
STATE = dict(active_slot=2, auto_switch=False, boot_auto_select=False,
             switching=False, slots=[dict(slot=1, present=True, ready=False)])


class SimSelection(unittest.TestCase):
    def run_switch(self, *, state=None, raw=None, slot='1', reject=False):
        with tempfile.TemporaryDirectory() as directory:
            calls = Path(directory) / 'calls'
            env = dict(os.environ, MOCK_STATE=json.dumps(state if state is not None else STATE),
                       MOCK_RAW=json.dumps(raw or {'slots_info': []}), CALLS=str(calls),
                       REJECT='1' if reject else '0', SOURCE=str(SOURCE), TARGET=slot)
            script = '''. "$SOURCE"
sim_native_status() { printf '%s' "$MOCK_STATE"; }
sim_rpc() {
  if [ "$2" = get_all_slots_info ]; then printf '%s' "$MOCK_RAW";
  else printf '%s\n' "$2" >> "$CALLS"; printf '{}'; fi
}
modem2_cli() {
  read -r slot
  printf '%s:%s\n' "$1" "$slot" >> "$CALLS"
  printf 'cmd_sim_mgr_switch_slot returned %s (test)\n' "$REJECT"
}
sim_native_switch "$TARGET"
'''
            reply = json.loads(subprocess.check_output(['sh', '-c', script], env=env))
            return reply, calls.read_text() if calls.exists() else ''

    def test_inactive_uninitialized_card_uses_slot(self):
        result, calls = self.run_switch()
        self.assertTrue(result['success'])
        self.assertFalse(result['already_active'])
        self.assertEqual(calls, 'sim_mgr_switch_slot:1\n')

    def test_ready_identity_uses_existing_native_method(self):
        raw = {'slots_info': [dict(slot=1, card_state=2, sim_state=7, imsi='001010123456789')]}
        result, calls = self.run_switch(raw=raw)
        self.assertTrue(result['success'])
        self.assertEqual(calls, 'set_active_sim\n')

    def test_absent_card_cannot_switch(self):
        result, calls = self.run_switch(state={**STATE, 'slots': [dict(slot=1, present=False)]})
        self.assertEqual(result['error'], 'sim_not_ready')
        self.assertEqual(calls, '')

    def test_automatic_mode_still_blocks(self):
        result, calls = self.run_switch(state={**STATE, 'auto_switch': True})
        self.assertEqual(result['error'], 'automatic_selection')
        self.assertEqual(calls, '')

    def test_concurrent_switch_still_blocks(self):
        result, calls = self.run_switch(state={**STATE, 'switching': True})
        self.assertEqual(result['error'], 'sim_busy')
        self.assertEqual(calls, '')

    def test_rejected_slot_command_is_failure(self):
        result, _ = self.run_switch(reject=True)
        self.assertEqual(result['error'], 'sim_switch_failed')

    def test_already_active_has_no_write(self):
        result, calls = self.run_switch(state={**STATE, 'active_slot': 1})
        self.assertTrue(result['already_active'])
        self.assertEqual(calls, '')

    def test_invalid_slot_has_no_write(self):
        result, calls = self.run_switch(slot='3')
        self.assertEqual(result['error'], 'invalid_slot')
        self.assertEqual(calls, '')

    def test_invalid_identity_is_not_sent_to_rpc(self):
        raw = {'slots_info': [dict(slot=1, card_state=2, sim_state=7, imsi='bad-identity')]}
        result, calls = self.run_switch(raw=raw)
        self.assertTrue(result['success'])
        self.assertEqual(calls, 'sim_mgr_switch_slot:1\n')


if __name__ == '__main__':
    unittest.main()
