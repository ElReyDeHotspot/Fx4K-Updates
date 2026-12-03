"""Exercise the eSIM bridge with an isolated fake modem; no card is changed."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

BASE = Path(__file__).resolve().parents[1]


class EsimBridge(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        for name in ['bin', 'lib', 'run']:
            (self.root / name).mkdir()
        for name in ['esim-native.sh', 'esim-api.sh', 'esim-worker.sh']:
            text = (BASE / 'runtime' / name).read_text().replace(
                '. /data/qmanager-inseego/native.sh', f'. "{self.root}/native.sh"')
            (self.root / name).write_text(text)
        (self.root / 'native.sh').write_text(
            f'QM_ROOT="{self.root}"\nQM_RUN="$QM_ROOT/run"\n'
            'PATH="$QM_ROOT/bin:$PATH"\nexport QM_ROOT\numask 077\n'
            'native_identity_guard() { [ "${BAD_DEVICE:-0}" = 0 ]; }\n')
        # Reuse the actual release auth/origin library with its paths relocated.
        cgi = os.environ.get('ESIM_CGI_BASE')
        if not cgi:
            self.fail('Set ESIM_CGI_BASE to the baseline lib/cgi_base.sh')
        library = Path(cgi).read_text().replace('/data/qmanager-inseego', str(self.root))
        (self.root / 'lib/cgi_base.sh').write_text(library)
        (self.root / 'lib/cgi_auth.sh').write_text('require_auth() {\n'
            ' [ "${TEST_AUTH:-0}" = 1 ] && return 0\n'
            ' printf "Status: 401 Unauthorized\\n"; cgi_headers; echo \'{"success":false}\'; exit 0\n}\n')
        (self.root / 'network.sh').write_text('net_spawn() { return 0; }\n')
        self.write_exe('modem-agent', '''#!/bin/sh
echo "$1" >> "$QM_ROOT/run/calls"
[ "${AGENT_FAIL:-0}" = 0 ] || exit 1
case "$1" in
--esim-info) echo '{"eid":"test-eid","isdr_direct_ready":true,"profiles":[{"profile_id":1,"name":"Factory","state":"enabled"},{"profile_id":2,"name":"Test","state":"disabled"}]}' ;;
--esim-enable) echo '{"success":true}' ;;
--esim-download) echo '{"success":true}' ;;
--esim-unlock) echo '{"read_back_hex":"00","already_unlocked":false}' ;;
*) exit 2;;
esac
''')

    def write_exe(self, name, content):
        p = self.root / 'bin' / name
        p.write_text(content)
        p.chmod(0o755)

    def api(self, value=None, **extra):
        body = json.dumps(value) if value is not None else ''
        env = dict(os.environ, TEST_AUTH='1', REQUEST_METHOD='POST' if value else 'GET',
                   CONTENT_LENGTH=str(len(body)), HTTP_HOST='router', HTTP_ORIGIN='http://router')
        env.update(extra)
        result = subprocess.run(['sh', str(self.root / 'esim-api.sh')], input=body,
                                text=True, capture_output=True, env=env, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout.split('\n\n', 1)[1])

    def run_worker(self, action, **extra):
        result = subprocess.run(['sh', str(self.root / 'esim-worker.sh'), action],
            env=dict(os.environ, **extra), text=True, capture_output=True, timeout=10)
        return result, json.loads((self.root / 'run/esim-status.json').read_text())

    def test_auth_origin_confirmation_and_actions(self):
        self.assertFalse(self.api(TEST_AUTH='0')['success'])
        self.assertFalse(self.api({'action': 'unlock', 'confirmed': True}, HTTP_ORIGIN='https://evil.test')['success'])
        self.assertFalse(self.api({'action': 'unlock'})['success'])
        self.assertFalse(self.api({'action': 'reboot', 'confirmed': True})['success'])
        self.assertFalse(self.api({'action': 'unlock', 'confirmed': True}, BAD_DEVICE='1')['success'])
        self.assertFalse((self.root / 'run/calls').exists())

    def test_lpa_and_profile_validation(self):
        for code in ['', 'wrong', 'LPA:1$$token', 'LPA:1$server$', 'LPA:1$server/path$token', 'LPA:1$server$token\n']:
            self.assertFalse(self.api({'action': 'download', 'confirmed': True, 'lpa': code})['success'], repr(code))
        for profile in [-1, 0, 1.5, '2;reboot', 65536]:
            self.assertFalse(self.api({'action': 'enable', 'confirmed': True, 'profile_id': profile})['success'])

    def test_download_secret_is_cleaned_and_not_in_status(self):
        code = 'LPA:1$smdp.example$private-activation-code'
        reply = self.api({'action': 'download', 'confirmed': True, 'lpa': code})
        self.assertTrue(reply['success'])
        self.assertNotIn('private-activation-code', json.dumps(reply))
        self.assertEqual((self.root / 'run/esim-request.json').stat().st_mode & 0o777, 0o600)
        result, state = self.run_worker('download')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(state['phase'], 'complete')
        self.assertFalse((self.root / 'run/esim-request.json').exists())
        self.assertNotIn('private-activation-code', (self.root / 'run/esim-status.json').read_text())

    def test_unknown_profile_never_reaches_enable(self):
        self.api({'action': 'enable', 'confirmed': True, 'profile_id': 99})
        result, state = self.run_worker('enable')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(state['phase'], 'failed')
        self.assertNotIn('--esim-enable', (self.root / 'run/calls').read_text())

    def test_enable_and_unlock_and_modem_failure(self):
        self.api({'action': 'enable', 'confirmed': True, 'profile_id': 2})
        result, state = self.run_worker('enable')
        self.assertEqual(result.returncode, 0, result.stderr + json.dumps(state) + (self.root / 'run/calls').read_text())
        self.assertEqual(state['phase'], 'complete')
        self.assertTrue(self.api({'action': 'unlock', 'confirmed': True})['success'])
        result, state = self.run_worker('unlock')
        self.assertEqual(result.returncode, 0, result.stderr + json.dumps(state))
        self.assertIn('Reboot once', state['message'])
        self.api({'action': 'info'})
        result, state = self.run_worker('info', AGENT_FAIL='1')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(state['phase'], 'failed')

    def test_duplicate_and_network_lock(self):
        self.api({'action': 'info'})
        self.assertFalse(self.api({'action': 'info'})['success'])
        lock = subprocess.Popen(['flock', str(self.root / 'run/network-write.lock'), 'sleep', '20'])
        self.addCleanup(lock.wait)
        self.addCleanup(lock.terminate)
        import time
        time.sleep(0.1)
        result, state = self.run_worker('info')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('network or SIM change', state['message'])
        self.assertFalse((self.root / 'run/calls').exists())

    def test_bundled_agent(self):
        import hashlib
        agent = BASE / 'runtime/bin/modem-agent'
        self.assertEqual(hashlib.sha256(agent.read_bytes()).hexdigest(), '831e0123f6e43feaaa36bd176a80c448eae5b5b9fd68fe0e36e73f7839edf38b')
        self.assertEqual(agent.read_bytes()[:6], b'\x7fELF\x02\x01')
        self.assertEqual(int.from_bytes(agent.read_bytes()[18:20], 'little'), 183)


if __name__ == '__main__':
    unittest.main()
