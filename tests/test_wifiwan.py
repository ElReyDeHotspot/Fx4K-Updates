"""Wi-Fi WAN boundaries: no hardware or private credentials required."""
import json,os,subprocess,tempfile,unittest
from pathlib import Path
R=Path(__file__).resolve().parents[1]/'runtime'
class WifiWan(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name)
  for d in ['config','state','run','bin']:(self.root/d).mkdir()
  (self.root/'bin/wifi-psk').write_text('public test helper')
  self.env=dict(os.environ,QM_ROOT=str(self.root),QM_RUN=str(self.root/'run'))
 def shell(self,body):
  return subprocess.run(['bash','-c',f'. "{R}/wifiwan-native.sh"\n'+body],env=self.env,text=True,capture_output=True,check=True).stdout
 def test_status_never_returns_key(self):
  (self.root/'config/wifi-wan.json').write_text(json.dumps(dict(enabled=True,ssid='Public test',psk='a'*64)))
  s=self.shell('ww_capable(){ return 0; };ww_status');self.assertNotIn('a'*64,s);self.assertNotIn('psk',s);self.assertTrue(json.loads(s)['configured']['credentials_saved'])
 def test_readiness_requires_verified_fresh_state(self):
  for state in [{'phase':'failed'},{'phase':'online','updated_at':1}]:
   (self.root/'run/wifi-wan.json').write_text(json.dumps(state))
   self.assertEqual(self.shell('ww_ready && echo bad || echo blocked').strip(),'blocked')
 def test_private_proxy_and_source_fail_closed(self):
  out=self.shell('''ip(){ printf '%s\\n' "$*" >> "$QM_RUN/calls";return 0; }
uci(){ :; };ubus(){ echo '{}'; };ipcalc.sh(){ echo NETWORK=192.168.8.0; }
ww_route_proxy 192.168.8.2 24 192.168.8.1 '1.1.1.1 9.9.9.9'
cat "$QM_RUN/calls"
''')
  self.assertIn('priority 110 from 192.168.8.2/32 unreachable',out)
  self.assertIn('priority 101 to 1.1.1.1/32 table 4289',out)
  conf=(self.root/'run/wifi-wan-proxy.conf').read_text();self.assertIn('Listen 127.0.0.1',conf);self.assertIn('Bind 192.168.8.2',conf);self.assertIn('ConnectPort 443',conf);self.assertIn('PidFile "',conf)
  self.assertEqual((self.root/'run/wifi-wan-resolv.conf').read_text(),'nameserver 1.1.1.1\nnameserver 9.9.9.9\noptions timeout:2 attempts:2\n')
 def test_foreign_table_is_not_overwritten(self):
  out=self.shell('''ww_proxy_stop(){ :; };ww_route_clear(){ :; };ip(){ echo 'default dev other0'; };ipcalc.sh(){ echo NETWORK=192.168.8.0; };ww_route_proxy 192.168.8.2 24 192.168.8.1 1.1.1.1 && echo bad || echo blocked''')
  self.assertEqual(out.strip(),'blocked');self.assertFalse((self.root/'run/wifi-wan-proxy.conf').exists())
 def test_foreign_interface_is_not_replaced(self):
  out=self.shell('ip(){ return 0; };ww_station_start connect && echo bad || echo blocked');self.assertEqual(out.strip(),'blocked')
 def test_invalid_dhcp_input_rejected(self):
  self.assertEqual(self.shell('ww_route_proxy 192.168.8.2 33 192.168.8.1 1.1.1.1 && echo bad || echo blocked').strip(),'blocked')
 def test_restore_rejects_foreign_keys(self):
  (self.root/'state/wifi-wan-backup.json').write_text('{"wireless.profile1.key":"do-not-touch"}')
  self.assertEqual(self.shell('ww_restore && echo bad || echo blocked').strip(),'blocked')
 def test_proxy_is_replaced_after_helper_changes(self):
  (self.root/'run/wifi-wan-proxy-helper-sha256').write_text('old-helper-hash\n')
  self.assertEqual(self.shell('ww_proxy_current && echo bad || echo changed').strip(),'changed')
  out=self.shell('''sha256sum "$QM_ROOT/bin/wifi-psk" | awk '{print $1}' > "$QM_RUN/wifi-wan-proxy-helper-sha256"
ubus(){ echo '{"qmi-wifiwan-proxy":{"instances":{"proxy":{"running":true}}}}'; }
ww_proxy_current && echo current
''');self.assertEqual(out.strip(),'current')
  self.assertEqual(self.shell('ubus(){ echo "{}"; };ww_proxy_current && echo bad || echo missing').strip(),'missing')
 def test_cellular_probe_source_rule_cleanup(self):
  for interrupted in [False,True]:
   log=self.root/'run/probe-rules';log.unlink(missing_ok=True)
   script=f'''. "{R}/esim-connect.sh"
esim_interface_addresses(){{ echo 192.0.0.2/27; }}
esim_progress(){{ :; }}
ip(){{ echo "$*" >> "$QM_RUN/probe-rules";case "$*" in *'route show'*) echo 'default dev rmnet_data1 table 3';;esac; }}
esim_run(){{ {"exit 1" if interrupted else "echo 200 > \"$QM_RUN/esim-output\""}; }}
esim_check_family 4 rmnet_data1;true
'''
   subprocess.run(['bash','-c',script],env=self.env,text=True,capture_output=True,check=True)
   rules=log.read_text();self.assertIn('rule add priority 99 from 192.0.0.2 lookup 3',rules);self.assertIn('rule del priority 99 from 192.0.0.2 lookup 3',rules)
if __name__=='__main__':unittest.main()
