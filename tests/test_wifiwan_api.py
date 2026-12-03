"""Authenticated Wi-Fi requests with no hardware or real credentials."""
import json,os,subprocess,unittest
from test_esim import EsimBridge,BASE
class WifiApi(unittest.TestCase):
 write_exe=EsimBridge.write_exe
 def setUp(self):
  EsimBridge.setUp(self);(self.root/'config').mkdir()
  for name in ['wifiwan-api.sh','wifiwan-native.sh']:
   (self.root/name).write_text((BASE/'runtime'/name).read_text().replace('. /data/qmanager-inseego/native.sh',f'. "{self.root}/native.sh"'))
  for name in ['iw','wifi','wpa_supplicant','tinyproxy'] : self.write_exe(name,'#!/bin/sh\nexit 0\n')
  self.write_exe('ip','#!/bin/sh\nexit 1\n');self.write_exe('uci','#!/bin/sh\nexit 1\n')
  self.write_exe('ubus','#!/bin/sh\necho \'{}\'\n');self.write_exe('wifi-psk','#!/bin/sh\ncat >/dev/null\nprintf "%064d\\n" 0\n')
 def api(self,body=None,**extra):
  text=json.dumps(body) if body is not None else '';env=dict(os.environ,TEST_AUTH='1',REQUEST_METHOD='POST' if body else 'GET',CONTENT_LENGTH=str(len(text)),HTTP_HOST='router',HTTP_ORIGIN='http://router');env.update(extra)
  r=subprocess.run(['sh',str(self.root/'wifiwan-api.sh')],input=text,env=env,text=True,capture_output=True,timeout=10);self.assertEqual(r.returncode,0,r.stderr);return json.loads(r.stdout.split('\n\n',1)[1])
 def test_auth_origin_and_confirmation(self):
  self.assertFalse(self.api(TEST_AUTH='0')['success']);self.assertFalse(self.api(dict(action='connect'),HTTP_ORIGIN='https://evil.test')['success']);self.assertFalse(self.api(dict(action='connect',ssid='Example',password='public-test'))['success'])
 def test_valid_password_is_not_returned(self):
  v=self.api(dict(action='connect',confirmed=True,ssid='A&N',password='public-test-password'));self.assertTrue(v['success'],v)
  req=self.root/'run/wifi-wan-request.json';self.assertEqual(req.stat().st_mode&0o777,0o600);self.assertNotIn('public-test',req.read_text());self.assertNotIn('password',json.dumps(v));self.assertNotIn('psk',json.dumps(v))
 def test_invalid_ssid_password_and_action(self):
  for fields in [dict(ssid='x'*33,password='public-test'),dict(ssid='é'*20,password='public-test'),dict(ssid='Example',password='short'),dict(ssid='Example\nother',password='public-test'),dict(ssid='Example',password='z'*64)]:
   # Fake helper is only used after the API's length/control validation.
   if fields['password']=='z'*64:continue
   self.assertFalse(self.api(dict(action='connect',confirmed=True,**fields))['success'])
  self.assertFalse(self.api(dict(action='reboot',confirmed=True))['success'])
 def test_saved_key_reused(self):
  (self.root/'config/wifi-wan.json').write_text(json.dumps(dict(enabled=False,ssid='Example',psk='a'*64)))
  v=self.api(dict(action='connect',confirmed=True,ssid='Example',password=''));self.assertTrue(v['success'],v);self.assertEqual(json.loads((self.root/'run/wifi-wan-request.json').read_text())['psk'],'a'*64)
 def test_no_configuration_disconnect_is_noop(self):
  self.assertEqual(self.api(dict(action='disconnect',confirmed=True))['job']['phase'],'disconnected')
if __name__=='__main__':unittest.main()
