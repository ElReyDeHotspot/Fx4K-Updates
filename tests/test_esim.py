"""Exercise the eSIM bridge with an isolated fake modem; no card is changed."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest

BASE = Path(__file__).resolve().parents[1]


class EsimBridge(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        for name in ['bin', 'lib', 'run', 'state']:
            (self.root / name).mkdir()
        for name in ['esim-native.sh', 'esim-api.sh', 'esim-worker.sh', 'esim-apn.sh', 'esim-guide.sh']:
            text = (BASE / 'runtime' / name).read_text().replace(
                '. /data/qmanager-inseego/native.sh', f'. "{self.root}/native.sh"')
            if name == 'esim-guide.sh':
                text = text.replace('/proc/sys/kernel/random/boot_id', str(self.root / 'run/boot-id'))
            if name == 'esim-worker.sh':
                text = text.replace('sleep 4', ':').replace('sleep 8', ':').replace('sleep 2\n', ':\n')
            (self.root / name).write_text(text)
        (self.root / 'run/boot-id').write_text('test-boot-1\n')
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
printf '%s' "${HTTPS_PROXY:-direct}" > "$QM_ROOT/run/agent-proxy"
[ "${AGENT_FAIL:-0}" = 0 ] || exit 1
case "$1" in
--esim-info) echo '{"eid":"test-eid","isdr_direct_ready":true,"profiles":[{"profile_id":1,"name":"Factory","state":"enabled"},{"profile_id":2,"name":"Test","state":"disabled"}]}' ;;
--esim-enable) echo '{"success":true}' ;;
--esim-download) printf '%s' "$2" > "$QM_ROOT/run/agent-lpa"; echo '{"success":true}' ;;
--esim-unlock) echo '{"read_back_hex":"00","already_unlocked":false}' ;;
*) exit 2;;
esac
''')
        self.write_exe('ubus', '''#!/usr/bin/env python3
import json,os,sys
from pathlib import Path
r=Path(os.environ['QM_ROOT'])/'run'; _,obj,method,raw=sys.argv[1:]
with (r/'ubus-calls').open('a') as f:f.write(json.dumps([obj,method,json.loads(raw)])+'\\n')
if os.environ.get('UBUS_FAIL')==method:sys.exit(1)
if method.startswith('set_'):(r/(obj+'.'+method)).write_text(raw)
if method=='get_apn_feature_enabled':
 value=json.loads((r/'sysinterface.modem.set_apn_feature_enabled').read_text())
 if os.environ.get('READBACK_FAIL')=='1':value['custom_apn']=99
 print(json.dumps(value))
elif method=='get_profile':print((r/'sysinterface.modem.set_profile').read_text())
else: print('{}')
''')
        self.write_exe('modem2_cli', '''#!/bin/sh
case "$1" in
get_roam_guard_settings) printf 'International_roam_enabled:[%s]\\n' "$(cat "$QM_ROOT/run/guard" 2>/dev/null || echo 0)";;
set_roam_guard_settings) cat > "$QM_ROOT/run/guard-values"; echo 1 > "$QM_ROOT/run/guard";;
sim_mgr_get_active_slot) printf 'Active Slot: [%s]\\n' "${ACTIVE_SLOT:-2}";;
get_info|get_service_info|get_signal) echo 'Fixture status: [available]';;
*) exit 2;; esac
''')
        self.write_exe('nwcli', '#!/bin/sh\necho "$*" >> "$QM_ROOT/run/power-calls"\n')
        self.write_exe('uci', '#!/bin/sh\necho "$*" >> "$QM_ROOT/run/uci-calls"\n')
        self.write_exe('curl', '#!/bin/sh\nprintf "%s\\n" "$@" > "$QM_ROOT/run/curl-args"\n[ "${PROXY_FAIL:-0}" = 0 ]\n')
        self.write_exe('reboot', '#!/bin/sh\necho requested > "$QM_ROOT/run/reboot-requested"\n')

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
                                text=True, capture_output=True, env=env, timeout=15)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout.split('\n\n', 1)[1])

    def run_worker(self, action, **extra):
        result = subprocess.run(['sh', str(self.root / 'esim-worker.sh'), action],
            env=dict(os.environ, **extra), text=True, capture_output=True, timeout=15)
        return result, json.loads((self.root / 'run/esim-status.json').read_text())

    def test_auth_origin_confirmation_and_actions(self):
        self.assertFalse(self.api(TEST_AUTH='0')['success'])
        self.assertFalse(self.api({'action': 'unlock', 'confirmed': True}, HTTP_ORIGIN='https://evil.test')['success'])
        self.assertFalse(self.api({'action': 'unlock'})['success'])
        self.assertFalse(self.api({'action': 'reboot', 'confirmed': True})['success'])
        self.assertFalse(self.api({'action': 'unlock', 'confirmed': True}, BAD_DEVICE='1')['success'])
        self.assertFalse((self.root / 'run/calls').exists())

    def test_lpa_and_profile_validation(self):
        for code in ['', 'wrong', 'LPA:1$$token', 'LPA:1$server', 'LPA:1$server/path$token', 'LPA:1$server$token\n']:
            self.assertFalse(self.api({'action': 'download', 'confirmed': True, 'lpa': code})['success'], repr(code))
        for profile in [-1, 0, 1.5, '2;reboot', 65536]:
            self.assertFalse(self.api({'action': 'enable', 'confirmed': True, 'profile_id': profile})['success'])

    def test_address_only_and_full_lpa_pass_exact_matching_id(self):
        host='cust-005-v4-prod-atl2.gdsb.net'
        for route in ['direct','workstation']:
            for code,expected in [(host,f'LPA:1${host}$'),(f'1${host}$',f'LPA:1${host}$'),(f'LPA:1${host}$',f'LPA:1${host}$'),(f'LPA:1${host}$test-token',f'LPA:1${host}$test-token')]:
                result,state=self.submit('download',lpa=code,download_route=route)
                self.assertEqual(result.returncode,0,state)
                self.assertEqual((self.root/'run/agent-lpa').read_text(),expected)
                self.assertFalse((self.root/'run/esim-request.json').exists())
                self.assertNotIn(expected,json.dumps(state))
        for code in ['http://example.com','example..com','LPA:2$example.com$','1$$','LPA:1$example.com$'+('x'*256)]:
            self.assertFalse(self.api(dict(action='download',confirmed=True,lpa=code))['success'],code)

    def test_snapshot_uses_fresh_validated_radio_and_marks_read_time(self):
        provider = {'timestamp':int(time.time()),'platform':{'qmi_available':True},
            'network':{'type':'5G-SA'},'nr':{'arfcn':389070,'pci':855,'band':'N25','bandwidth':20},'lte':{}}
        (self.root/'run/status.json').write_text(json.dumps(provider))
        self.api({'action':'status'})
        result, state = self.run_worker('status')
        self.assertEqual(result.returncode,0,result.stderr)
        snapshot=json.loads((self.root/'run/esim-modem.json').read_text())
        self.assertEqual(snapshot['radio']['nr']['arfcn'],389070)
        self.assertIsInstance(snapshot['read_at'],int)
        provider['timestamp']-=60
        (self.root/'run/status.json').write_text(json.dumps(provider))
        self.api({'action':'status'})
        result,state=self.run_worker('status')
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertIsNone(json.loads((self.root/'run/esim-modem.json').read_text())['radio'])

    def test_old_power_off_is_blocked_and_physical_target_requires_confirmation(self):
        self.assertFalse(self.api({'action':'power_off','confirmed':True})['success'])
        self.assertFalse(self.api({'action':'return_physical','slot':1})['success'])
        for slot in [0,3,'1',None]:
            self.assertFalse(self.api({'action':'return_physical','slot':slot,'confirmed':True})['success'])
        self.assertTrue(self.api({'action':'return_physical','slot':2,'confirmed':True})['success'])
        self.assertFalse((self.root/'run/power-calls').exists())

    def test_queued_legacy_power_off_worker_cannot_write_gpio(self):
        (self.root/'run/esim-request.json').write_text('{"action":"power_off","confirmed":true}')
        result,state=self.run_worker('power_off')
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(state['phase'],'failed')
        self.assertIn('Return to Physical',state['message'])
        self.assertFalse((self.root/'run/power-calls').exists())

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
        self.assertEqual(hashlib.sha256(agent.read_bytes()).hexdigest(), 'eb7635b0b7eb2a80fddcc68c4a67e2ff919f41c3619c9d00f339000104b51387')
        self.assertEqual(agent.read_bytes()[:6], b'\x7fELF\x02\x01')
        self.assertEqual(int.from_bytes(agent.read_bytes()[18:20], 'little'), 183)

    def submit(self, action, **fields):
        reply = self.api(dict(action=action, confirmed=True, **fields))
        self.assertTrue(reply['success'], reply)
        return self.run_worker(action)

    def test_apn_validation_and_readback(self):
        for value in ['bad;reboot', 'x\n', '', '.apn', 'a..b', 'a'*101]:
            self.assertFalse(self.api(dict(action='apn', confirmed=True, apn_mode='custom', apn=value, roaming=True, mobile_data=True))['success'])
        result, state = self.submit('apn', apn_mode='custom', apn='carrier.example', roaming=True, mobile_data=True)
        self.assertEqual(result.returncode, 0, state)
        saved = json.loads((self.root/'run/esim-apn.json').read_text())
        self.assertEqual(saved['apn'], 'carrier.example')
        calls = [json.loads(line) for line in (self.root/'run/ubus-calls').read_text().splitlines()]
        self.assertIn(['sysinterface.modem.roaming','set_enabled',{'enabled':1}], calls)
        self.assertIn(['sysinterface.modem.cellulardata','set_enabled',{'enabled':1}], calls)
        self.assertTrue(saved['apn_readback_verified'])
        self.assertFalse((self.root/'run/guard-values').exists())

    def test_apn_failure_does_not_advance_guide(self):
        (self.root/'state/esim-guide.json').write_text('{"step":"apn","boot_id":"test-boot-1"}')
        self.api(dict(action='apn', confirmed=True, guided=True, apn_mode='custom', apn='carrier.example', roaming=False, mobile_data=False))
        result,state=self.run_worker('apn',READBACK_FAIL='1')
        self.assertNotEqual(result.returncode,0)
        self.assertIn('Some settings may have been applied',state['message'])
        self.assertEqual(self.api()['guide']['step'],'apn')
        self.assertFalse((self.root/'run/esim-apn.json').exists())

    def test_removed_preset_and_auto_preserves_profile(self):
        removed=self.api(dict(action='apn',confirmed=True,apn_mode='simbase',roaming=True,mobile_data=True))
        self.assertFalse(removed['success'])
        self.assertFalse((self.root/'run/guard-values').exists())
        result,state=self.submit('apn',apn_mode='auto',roaming=False,mobile_data=False)
        self.assertEqual(result.returncode,0,state)
        self.assertNotIn('set_profile',(self.root/'run/ubus-calls').read_text())
        self.assertFalse((self.root/'run/guard-values').exists())
        self.assertFalse(self.api(dict(action='apn',confirmed=True,apn_mode='custom',apn='carrier.example',roaming=True,mobile_data=True,simbase_roam_guard=True))['success'])

    def test_proxy_route_and_proxy_check(self):
        self.assertFalse(self.api(dict(action='download',confirmed=True,lpa='LPA:1$server$token',download_route='http://evil'))['success'])
        result,state=self.submit('download',lpa='LPA:1$server$token',download_route='workstation')
        self.assertEqual(result.returncode,0,state)
        self.assertEqual((self.root/'run/agent-proxy').read_text(),'http://127.0.0.1:8888')
        result,state=self.submit('download',lpa='LPA:1$server$token',download_route='direct')
        self.assertEqual(result.returncode,0,state)
        self.assertEqual((self.root/'run/agent-proxy').read_text(),'direct')
        result,state=self.submit('proxy_check')
        self.assertEqual(result.returncode,0,state)
        self.assertIn('http://127.0.0.1:8888',(self.root/'run/curl-args').read_text())

    def test_guided_flow_resumes_only_after_reboot(self):
        self.assertEqual(self.submit('guide_start')[0].returncode,0)
        self.assertEqual(self.api()['guide']['step'],'unlock')
        result,state=self.submit('unlock',guided=True)
        self.assertEqual(result.returncode,0,state)
        self.assertEqual(self.api()['guide']['step'],'reboot')
        result,state=self.submit('power',guided=True)
        self.assertNotEqual(result.returncode,0)
        self.assertFalse((self.root/'run/power-calls').exists())
        self.assertEqual(self.submit('guide_reboot',guided=True)[0].returncode,0)
        self.assertTrue((self.root/'run/reboot-requested').exists())
        self.assertEqual(self.api()['guide']['step'],'reboot')
        (self.root/'run/boot-id').write_text('test-boot-2\n')
        self.assertEqual(self.api()['guide']['step'],'power')
        for action,fields in [('power',{}),('guide_use_existing',{}),('enable',{'profile_id':2}),('apn',{'apn_mode':'auto','roaming':True,'mobile_data':True})]:
            result,state=self.submit(action,guided=True,**fields)
            self.assertEqual(result.returncode,0,state)
        self.assertEqual(self.api()['guide']['step'],'finish')
        self.api(dict(action='guide_finish',guided=True,confirmed=True))
        result,state=self.run_worker('guide_finish',ACTIVE_SLOT='1')
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(self.api()['guide']['step'],'finish')
        result,state=self.submit('guide_finish',guided=True)
        self.assertEqual(result.returncode,0,state)
        self.assertEqual(self.api()['guide']['step'],'complete')

    def test_proxy_failure_and_roaming_failure(self):
        self.api(dict(action='proxy_check'))
        result,state=self.run_worker('proxy_check',PROXY_FAIL='1')
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(state['phase'],'failed')
        self.api(dict(action='apn',confirmed=True,apn_mode='auto',roaming=False,mobile_data=False))
        result,state=self.run_worker('apn',UBUS_FAIL='set_enabled')
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(state['phase'],'failed')

    def test_guide_does_not_store_secrets_or_skip_steps(self):
        self.submit('guide_start')
        result,state=self.submit('enable',profile_id=2,guided=True)
        self.assertNotEqual(result.returncode,0)
        self.assertFalse((self.root/'run/calls').exists())
        self.submit('guide_cancel')
        self.assertEqual(self.api()['guide']['step'],'idle')
        (self.root/'state/esim-guide.json').write_text('{"step":"download","boot_id":"test-boot-1"}')
        result,state=self.submit('download',guided=True,lpa='LPA:1$server$private-code')
        self.assertEqual(result.returncode,0,state)
        self.assertEqual(self.api()['guide']['step'],'enable')
        self.assertNotIn('private-code',(self.root/'state/esim-guide.json').read_text())
        self.assertFalse((self.root/'run/esim-request.json').exists())


if __name__ == '__main__':
    unittest.main()
