"""Check the published package's index hashes, delta and embedded predecessor."""
from pathlib import Path
import hashlib,io,json,tarfile
repo=Path(__file__).resolve().parent.parent
fields=dict(line.split(': ',1) for line in (repo/'feed/Packages').read_text().splitlines() if ': ' in line)
p=repo/'feed'/fields['Filename'];raw=p.read_bytes()
assert len(raw)==int(fields['Size']) and hashlib.sha256(raw).hexdigest()==fields['SHA256sum']
assert fields['Version']=='0.1.35+inseego.48-1' and fields['Architecture']=='aarch64_cortex-a53'
with tarfile.open(p) as outer:
 with tarfile.open(fileobj=io.BytesIO(outer.extractfile('./data.tar.gz').read())) as data:
  worker=data.extractfile('./data/.fx4k-updates/apply-qmanager.sh').read().decode()
  delta=data.extractfile('./data/.fx4k-updates/incoming.tar.gz').read()
  assert "previous='0.1.35+inseego.19-1 7782b06acaf2c7e3ee98f1e2d0090b5da96198ba26e110f2f3df47351f28ab7b\n0.1.35+inseego.20-2 bf9d9b01e31fcebd6862dc468cb0a6fba543fbf30716bbc12f1375e7e9993113\n0.1.35+inseego.20-3 bf9d9b01e31fcebd6862dc468cb0a6fba543fbf30716bbc12f1375e7e9993113\n0.1.35+inseego.21-1 e7ab7189af174811d5154c3eb11549db9249b4350e26d5dfc737c2136c20fd8a\n0.1.35+inseego.22-1 614257b3a65ac266fbd7e9c64ba3978ca43477a24d9d72423c3621e45e63e98d\n0.1.35+inseego.23-2 b608e1a84274ef3e215cb7844a54e7ec08c9a64de0a8d168d2364e95ac4653b8\n0.1.35+inseego.24-1 4d05bc9298d6711ce4e56beae163415984ebfaf08075194cf39c7680a5b1f789\n0.1.35+inseego.25-1 f67b03bcc5ae602a732e8cd5ae3ec950e535d46cc880e30d842e31bad78c3ed5\n0.1.35+inseego.26-1 979b0607c8b33dae0fe1e45746fe5a1abe9cf13e301fafd02dbd724178f1816d\n0.1.35+inseego.27-1 dade3f17e2c72455bba62d24fb7b1538e5cc7e1f1603f6a21d2b55887b3ced65\n0.1.35+inseego.28-2 1a7a14ef8c1731c2d8228bdd12e7fde12bfb126c7894b89934622293952c3a23\n0.1.35+inseego.29-2 e9f934c1fca86e6ed1e35b20a61e1e5ff4598a78d5e242472c229b0b9da9d8ba\n0.1.35+inseego.30-2 fc9a89ac68e47f29bf8d9ae5c7cfd94efce4d8dfd07b5b39c0abb67a6d74b6ec\n0.1.35+inseego.31-2 3e8e395cde9b5fb8e21134fd4e3ef3e5106443942ac3ae61f13a744b3ac7ea65\n0.1.35+inseego.31-3 d67c4adbf3fc0d1b4871f61cb159ad36ac8404b61119f9ffb6e6263f0d7d0f23\n0.1.35+inseego.32-1 3d56d5c14f13374eb202192ced2f0bf87e2a549d433e1b7ecc5c0553df6d47b8\n0.1.35+inseego.33-1 e8c147b2d6026e03063aefdb3d2b1bbdcee9f03b351c500349d00e617265791f\n0.1.35+inseego.33-2 900a7066817fc97caf08df1aafc4941696f1f1ea6b91bde836efc49a2858164c\n0.1.35+inseego.33-3 039e46c50cc3dc46f7ce0890b006ca58ae772c8d9603496f1cb6f1e78b59e6b9\n0.1.35+inseego.34-2 5aa44e77160b76f52417a923690ef11078e160f4f514a8d25e5c7760826ad4b4\n0.1.35+inseego.35-2 48500c625f8b99a7be4e35ed1efa57b156b385b4f29d0cb808688ee89e378797\n0.1.35+inseego.35-3 77de82affd346ae54fb6ea0e749eaa2ef09ea1aa50d49f4422976a9c136bab86\n0.1.35+inseego.35-4 5fa815d14e8c0f3e5e160edac310a7e5c598938c82cae8908b796a57057a57b4\n0.1.35+inseego.36-1 8062af1a53c69c8cecc843a0ae896c06903756d331204c85a8ada55fae9e1d72\n0.1.35+inseego.37-1 cf705db0050c6b483626b6f520abbd4222dce06ed537113cc811156430532363\n0.1.35+inseego.37-3 93e2f4f20c86f453f50b447208d731d622e59a45a903efb18e7a76713e11eead\n0.1.35+inseego.38-3 7b02eb04d33a1c29933007d96c77e9efffc94e3150cf9ef90cebb9a4b2f986d6\n0.1.35+inseego.38-4 48d80c1213308b08812d5da947f675408d8fe8be07e64177834df79e861ebee7\n0.1.35+inseego.38-5 50df170589a888105f532110e487519a596ccd20c54f7aa6e171bd39a32a82a7\n0.1.35+inseego.38-6 5a44d8073d78d9e8258e06b2c9ddae9a999041894495f566bc473fe21ccd247f\n0.1.35+inseego.39-1 e363ab9bebd87b54ca49ef52fb1250d086a83b68cbd01298e62a2d086bbe7803\n0.1.35+inseego.40-2 265ea1dea471ec557a9bb5d5739206910ea363552a82410c3c5b9903ced3ff3b\n0.1.35+inseego.41-1 f7cbf5e90cbe87470978ae919925d36776ddc1a35aec7b5b9b520670722d9c40\n0.1.35+inseego.42-1 01c59dd7a89297cc61f2ca9a0909b671f7aea69f3343f59a4b3200af8b216eba\n0.1.35+inseego.43-1 abf8c80f5b16bb212a540b972f53d0110fe7a6197104db8c8a03dc9182f6bf4c\n0.1.35+inseego.44-1 3736b088a3e7b629e13504716f571861633d2c89c622a20ec826d3ab4c257ee6\n0.1.35+inseego.45-1 54241157483a76bcd63b46530f151c757fdc6bce43e19c26eab81e66bd902cf3\n0.1.35+inseego.45-2 28a1227a092bb5530d355b51a1aca2750d76c0970d4320cb43db52d8ef4c15c9\n0.1.35+inseego.45-3 5bc7176b639513be2c57dddf83edbd29a8c4cda1a9fd1f5c1ca6b3c7c7dae572\n0.1.35+inseego.46-1 ad0362776b2bb8af29034ec4203a586c3e970b37a52bd32288b3be58d52c1f92\n0.1.35+inseego.46-2 3eb2498f6bc2e2d3315cfc7d5abf8eba85d74d6fd6edfea574ac06dddb891196\n0.1.35+inseego.47-1 8a57f0057d95d39d7593e7221544713a29e837d857380a8ce8711ed8eb6202ab'" in worker
  assert 'touch "$root/$file"' in worker
  assert "patch_hash='"+hashlib.sha256(delta).hexdigest()+"'" in worker
  assert "'authentication file changed'" in worker and 'rollback' in worker
 with tarfile.open(fileobj=io.BytesIO(delta)) as t:
  names=t.getnames()
  assert all(not n.startswith(('./config/','./state/','./vendor/')) for n in names)
  for name in ['oem-settings-api.sh','oem-settings-worker.sh','www/cgi-bin/quecmanager/network/oem_wifi.sh','www/cgi-bin/quecmanager/cellular/oem_apn.sh','www/cgi-bin/quecmanager/cellular/network_mode.sh','licenses/goubus/LICENSE']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
  for page in ['www/local-network/wifi-controls/index.html','www/cellular/apn/index.html','www/cellular/settings/apn-management/index.html']:
   assert './'+page in names
  traffic_chunks=[n for n in names if n.startswith('./www/_next/static/chunks/app/local-network/traffic-engine/page-') and n.endswith('.js')]
  assert any(b'https://fast.com/' in t.extractfile(n).read() and b'iframe' in t.extractfile(n).read() and b'Close test' in t.extractfile(n).read() for n in traffic_chunks)
  needed=['bin/qmi-read','radio.sh','nas-decode.jq','radio-merge.jq','fx4k-update-api.sh','fx4k-update-worker.sh','www/cgi-bin/quecmanager/system/fx4k_update.sh','www/system-settings/software-update/index.html','www/cellular/index.html']
  assert all('./'+n in names for n in needed)
  for name in ['bin/qmi-read','radio.sh','nas-decode.jq','radio-merge.jq','qmi-read.json','fx4k-update-api.sh','fx4k-update-worker.sh']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
  manifest=json.loads(t.extractfile('./qmi-read.json').read())
  assert hashlib.sha256(t.extractfile('./bin/qmi-read').read()).hexdigest()==manifest['sha256']
  assert hashlib.sha256(t.extractfile('./qmi-read.c').read()).hexdigest()==manifest['source_sha256']
  observer=json.loads(t.extractfile('./nr-bwp-watch.json').read())
  assert hashlib.sha256(t.extractfile('./bin/nr-bwp-watch').read()).hexdigest()==observer['sha256']
  assert hashlib.sha256(t.extractfile('./nr-bwp-watch.c').read()).hexdigest()==observer['source_sha256']
  assert t.getmember('./bin/nr-bwp-watch').mode & 0o111
  for name in ['nr-bwp-cache.jq','poller.sh','nr-bwp-merge.jq','sim-native.sh','nr-bwp-watch.c','physical-return.sh','sim-readback.sh','sim-api.sh','uim-slots-decode.jq']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
  for name in ['wifiwan-native.sh','wifiwan-api.sh','wifiwan-worker.sh','wifi-psk.c','bin/wifi-psk','service.sh','www/cgi-bin/quecmanager/network/wifi_wan.sh']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
  assert t.getmember('./bin/wifi-psk').mode & 0o111
  wifi=json.loads(t.extractfile('./wifi-psk.json').read())
  assert wifi['sha256']==hashlib.sha256(t.extractfile('./bin/wifi-psk').read()).hexdigest()
  assert wifi['source_sha256']==hashlib.sha256(t.extractfile('./wifi-psk.c').read()).hexdigest()
  assert './www/local-network/wifi-wan/index.html' in names
  for name in ['firmware-ota-default.sh','firmware-ota-boot.sh','firmware-ota-native.sh','firmware-ota-worker.sh','firmware-ota-api.sh','www/cgi-bin/quecmanager/system/firmware_ota.sh']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
   assert t.getmember('./'+name).mode & 0o111
  system_chunks=[n for n in names if n.startswith('./www/_next/static/chunks/app/system-settings/page-') and n.endswith('.js')]
  assert any(b'Firmware OTA' in t.extractfile(n).read() for n in system_chunks)
  for name in ['zerotier-native.sh','zerotier-api.sh','zerotier-startup.sh','zerotier-monitor.sh','service.sh','api.sh','www/cgi-bin/quecmanager/vpn/zerotier.sh']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
   assert t.getmember('./'+name).mode & 0o111
  zt=json.loads(t.extractfile('./zerotier.json').read())
  assert hashlib.sha256(t.extractfile('./bin/zerotier-one').read()).hexdigest()==zt['sha256']
  assert hashlib.sha256((repo/zt['source_archive']).read_bytes()).hexdigest()==zt['source_archive_sha256']
  assert './www/monitoring/zerotier/index.html' in names
  assert './licenses/zerotier/LICENSE-MPL.txt' in names
  for name in ['ssh-web-native.sh','ssh-web-auth.sh','www/cgi-bin/quecmanager/system/ssh_terminal.sh']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
   assert t.getmember('./'+name).mode & 0o111
  sshweb=json.loads(t.extractfile('./ssh-web.json').read())
  assert hashlib.sha256(t.extractfile('./bin/ssh-web').read()).hexdigest()==sshweb['sha256']
  assert hashlib.sha256((repo/'tools/ssh-web/main.go').read_bytes()).hexdigest()==sshweb['source_sha256']
  assert './www/system-settings/ssh-terminal/index.html' in names
  assert './www/vendor/ssh-terminal/xterm.js' in names
  for name in ['sqm-native.sh','sqm-api.sh','sqm-worker.sh','sqm-test.sh','sqm-smart.sh','sqm-smart-policy.sh','www/cgi-bin/quecmanager/network/sqm.sh']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
   assert t.getmember('./'+name).mode & 0o111
  assert './www/local-network/sqm/index.html' in names
  for name in ['sqm-adaptive.sh','sqm-adaptive-policy.jq','reboot-recorder-engine.sh','reboot-recorder-native.sh','www/cgi-bin/quecmanager/system/reboot_recorder.sh','www/cgi-bin/quecmanager/system/battery.sh']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
  assert './www/system-settings/reboot-recorder/index.html' in names
  for name in ['speedify-web-native.sh','speedify-web-action.sh','speedify-web.json','speedify.json','speedify-native.sh','speedify-run.sh','speedify-api.sh','speedify-install.sh','speedify-monitor.sh','speedify-resume.sh','www/cgi-bin/quecmanager/network/wan_bonding.sh']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
  webmeta=json.loads(t.extractfile('./speedify-web.json').read())
  assert hashlib.sha256(t.extractfile('./bin/speedify-web').read()).hexdigest()==webmeta['sha256']
  assert t.getmember('./bin/speedify-web').mode & 0o111
  for name,digest in webmeta['sources'].items():
   assert hashlib.sha256((repo/'tools/speedify-web'/name).read_bytes()).hexdigest()==digest
  assert not any('/luci-app-speedify/docroot/' in n for n in names)
  assert './www/local-network/wan-bonding/index.html' in names
  for name in ['fx4k-update-native.sh','fx4k-auto-monitor.sh','live-traffic-native.sh','live-traffic-api.sh','live-traffic-resume.sh','blocklist-worker.sh','blocklist-monitor.sh','www/cgi-bin/quecmanager/network/live_traffic.sh']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
  for name in ['opkg-maintenance.sh','opkg-maintenance-native.sh']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
   assert t.getmember('./'+name).mode & 0o111
  assert './www/local-network/live-traffic/index.html' in names
  trafficmeta=json.loads(t.extractfile('./live-traffic.json').read())
  assert hashlib.sha256(t.extractfile('./bin/live-traffic').read()).hexdigest()==trafficmeta['sha256']
  for name,digest in trafficmeta['sources'].items():
   assert hashlib.sha256((repo/'tools/live-traffic'/name).read_bytes()).hexdigest()==digest

  assert t.extractfile('./bin/qmanager_reset_password').read()==(repo/'runtime/bin/qmanager_reset_password').read_bytes()
  assert t.getmember('./bin/qmanager_reset_password').mode & 0o111
  recovery=json.loads(t.extractfile('./www/locales/en/common.json').read())['login']['recovery']
  assert recovery['toggle']=='Forgot password?'
  assert 'QManager' in recovery['web_heading']
  assert 'ssh_steps' not in recovery
  assert not any('/speedify_' in n or n.endswith('/speedify/speedify') for n in names)
  agent=t.getmember('./bin/modem-agent')
  assert agent.mode & 0o111
  assert hashlib.sha256(t.extractfile(agent).read()).hexdigest()=='eb7635b0b7eb2a80fddcc68c4a67e2ff919f41c3619c9d00f339000104b51387'
  for name in ['modem-agent.json','modem-agent-patch.json']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
  patch=json.loads(t.extractfile('./modem-agent-patch.json').read())
  assert patch['patched_sha256']==hashlib.sha256(t.extractfile(agent).read()).hexdigest()
  for name in ['esim-api.sh','esim-native.sh','esim-worker.sh','esim-apn.sh','esim-guide.sh','esim-connect.sh','www/cgi-bin/quecmanager/cellular/inseego_esim.sh']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
   assert t.getmember('./'+name).mode & 0o111
  html=t.extractfile('./www/cellular/settings/index.html').read()
  chunks=[n for n in names if n.startswith('./www/_next/static/chunks/app/cellular/settings/page-') and n.endswith('.js')]
  assert any(n.removeprefix('./www/').encode() in html and b'eSIM management' in t.extractfile(n).read() and b'Activation code' in t.extractfile(n).read() for n in chunks)
  assert any(all(text in t.extractfile(n).read() for text in [b'Guided full setup',b'APN and roaming',b'Workstation USB proxy',b'eUICC information',b'Active SIM identity',b'Advanced diagnostics']) for n in chunks)
  assert any(all(text in t.extractfile(n).read() for text in [b'Select Slot',b'Setup eSIM',b'Return to Physical',b'Advanced SIM settings']) for n in chunks)
  assert any(n.removeprefix('./www/').encode() in html and b'Address-only downloads use a blank matching ID' in t.extractfile(n).read() for n in chunks)
  assert any(n.removeprefix('./www/').encode() in html and b'Use eSIM' in t.extractfile(n).read() and b'Download and use eSIM' in t.extractfile(n).read() for n in chunks)
  kit=t.extractfile('./www/tools/esim-workstation-proxy.zip').read()
  assert kit==(repo/'runtime/www/tools/esim-workstation-proxy.zip').read_bytes()
  for name in ['bin/net-control','net-control.json','dns-api.sh','dns-native.sh','dns-worker.sh','dns-monitor.sh','wireguard-native.sh','wireguard-api.sh','wireguard-worker.sh','wireguard-monitor.sh','wireguard-resume.sh','wireguard.json','lib/cgi_base.sh','www/cgi-bin/quecmanager/network/manual_dns.sh','www/cgi-bin/quecmanager/vpn/wireguard.sh']:
   assert t.extractfile('./'+name).read()==(repo/'runtime'/name).read_bytes(),name
  prereq=json.loads(t.extractfile('./stat.json').read())
  assert prereq['package_sha256'] in worker and prereq['sha256'] in worker
  assert (worker.index('Installed verified application stat prerequisite.') < worker.index('sh \"$root/service.sh\" stop'))
  assert 'QManager is already stopped' in worker
  netmeta=json.loads(t.extractfile('./net-control.json').read())
  assert hashlib.sha256(t.extractfile('./bin/net-control').read()).hexdigest()==netmeta['sha256']
  vpnmeta=json.loads(t.extractfile('./wireguard.json').read())
  optional=repo/'packages/wireguard-tools-arm64-1.tar.gz'
  assert hashlib.sha256(optional.read_bytes()).hexdigest()==vpnmeta['sha256']
  with tarfile.open(optional) as tools:
   for binary,sha in vpnmeta['binaries'].items():assert hashlib.sha256(tools.extractfile('bin/'+binary).read()).hexdigest()==sha
  for page in ['www/local-network/manual-dns/index.html','www/monitoring/warp-wireguard/index.html']:assert './'+page in names
print('PASS: index/package/delta/helper hashes, predecessor, changed sources, UI pages, preservation boundary')
