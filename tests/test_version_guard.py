"""The runtime guard must work without recursively acquiring opkg's lock."""
from pathlib import Path
import re,subprocess
source=(Path(__file__).resolve().parent.parent/'apply-qmanager.sh').read_text()
program=re.search(r'awk -v candidate="\$version" -v installed="\$current" \'(.*?)\' \|\| fail',source,re.S).group(1)
assert 'opkg compare-versions' not in source
for candidate,installed,newer in [
 ('0.1.35+inseego.20-2','0.1.35+inseego.19-1',True),
 ('0.1.35+inseego.20-2','0.1.35+inseego.20-1',True),
 ('0.1.35+inseego.20-2','0.1.35+inseego.20-2',False),
 ('0.1.35+inseego.9-1','0.1.35+inseego.19-1',False),
 ('0.1.36+inseego.1-1','0.1.35+inseego.20-2',True),
 ('0.2.0+inseego.1-1','0.1.99+inseego.99-9',True),
]:
 result=subprocess.run(['awk','-v','candidate='+candidate,'-v','installed='+installed,program])
 assert (result.returncode==0)==newer,(candidate,installed)
print('PASS: version guard monotonicity without nested opkg')
