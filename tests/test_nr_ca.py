import json,subprocess,copy
from pathlib import Path
import tempfile
root=Path(__file__).resolve().parent/'fixtures'
stage=root.parent.parent/'runtime'
_scratch=tempfile.TemporaryDirectory();fixtures=Path(_scratch.name)
samples=[json.loads(l) for l in (root/'speedtest-nr-live.ndjson').read_text(encoding='utf-8-sig').splitlines() if l.strip()]
sample=next(r for r in samples if r.get('test',{}).get('phase')=='download')
base=json.loads((root/'status-base.json').read_text())
def save(name,obj):
 p=fixtures/(name+'.json');p.write_text(json.dumps(obj));return str(p)
def run(arfcn=None,nr_ca=None,rf=None,cell=None):
 args=['jq','-n']
 values={k:json.loads((root/('nas-'+k+'.json')).read_text()) for k in ['rf','cell','signal','ca']}
 values.update(arfcn=arfcn if arfcn is not None else sample['arfcn'],nr_ca=nr_ca if nr_ca is not None else sample['nr_ca'])
 if rf is not None:values['rf']=rf
 if cell is not None:values['cell']=cell
 values['enums']=json.loads((root/'nas-enums.json').read_text())
 for key,val in values.items():args+=['--slurpfile',key,save(key,val)]
 args+=['--argjson','now','123','--argjson','thermals','[]','-f',str(stage/'nas-decode.jq')]
 radio=json.loads(subprocess.check_output(args));radio['vendor_ca']=[]
 result=json.loads(subprocess.check_output(['jq','--argjson','radio',json.dumps(radio),'--argjson','five','{}','-f',str(stage/'radio-merge.jq'),save('base',base)]))
 return result,radio
def freqs(values,rrc=1,neighbors=None):
 def le(n,w):return list(n.to_bytes(w,'little'))
 return {'success':True,'qmi_error':0,'tlvs':[{'type':27,'data':le(rrc,4)},{'type':28,'data':[len(values)]+sum([le(v,4) for v in values],[])},{'type':29,'data':[len(neighbors or [])]+sum([le(v,4) for v in neighbors or []],[])}]}
def check(condition):
 assert condition
out,_=run();nr=[c for c in out['network']['carrier_components'] if c['technology']=='NR']
check(out['network']['nr_ca_active'] is True and out['network']['nr_ca_count']==2)
check([c['earfcn'] for c in nr]==[501390,521310])
check(nr[1]['pci'] is None and nr[1]['bandwidth_mhz'] is None and nr[1]['rsrp'] is None)
check(out['network']['total_bandwidth_mhz'] is None and not out['network']['total_bandwidth_complete'])
out,_=run(freqs([521310,501390],neighbors=[521310,529999]));check(out['network']['nr_ca_count']==2)
check(out['network']['carrier_components'][0]['type']=='PCC' and out['network']['carrier_components'][0]['earfcn']==501390)
out,_=run(freqs([501390],neighbors=[521310]));check(out['network']['nr_ca_active'] is False and out['network']['nr_ca_count']==1)
for state in [0,2]:
 out,_=run(freqs([501390,521310],state));check(out['network']['nr_ca_active'] is False and out['network']['nr_ca_count']==1 and not out['network']['nr_ca_count_complete'])
for query in [{'success':False,'qmi_error':94,'tlvs':[]},freqs([521310]),freqs([501390,501390]),freqs([501390],9)]:
 out,_=run(query);check(out['network']['nr_ca_active'] is None and out['network']['nr_ca_count_complete'] is False)
bad=freqs([501390,521310]);bad['tlvs'][1]['data'].pop()
out,_=run(bad);check(out['network']['nr_ca_active'] is None)
stale=json.loads((root/'nas-cell.json').read_text())
next(t for t in stale['tlvs'] if t['type']==46)['data']=list((599000).to_bytes(4,'little'))
out,_=run(cell=stale)
check(out['network']['nr_ca_active'] is None and not out['network']['nr_ca_count_complete'] and not out['platform']['nr_cell_consistent'])
def entry(band,scs,pci,arfcn,valid,rsrp):
 return list(band.to_bytes(2,'little')+scs.to_bytes(4,'little')+pci.to_bytes(2,'little')+arfcn.to_bytes(4,'little')+bytes([valid])+rsrp.to_bytes(2,'little',signed=True))
enums=json.loads((root/'nas-enums.json').read_text());b41=int(next(k for k,v in enums['bands'].items() if v=='N41'))
detail={'success':True,'qmi_error':0,'tlvs':[{'type':16,'data':[1]},{'type':17,'data':[2]+entry(b41,1,716,501390,1,-98)+entry(b41,1,717,521310,1,-101)}]}
out,radio=run(nr_ca=detail);scc=out['network']['carrier_components'][1]
check(scc['pci']==717 and scc['rsrp']==-101 and scc['band']=='N41' and scc['scs']==30)
check(scc['bandwidth_mhz'] is None)
detail['tlvs'][1]['data'][-3]=0
out,_=run(nr_ca=detail);check(out['network']['carrier_components'][1]['rsrp'] is None)
detail['tlvs'][1]['data'].pop()
out,radio=run(nr_ca=detail);check(radio['nr_carriers']['details']==[])
check(out['network']['carrier_components'][1]['pci'] is None)
# Every captured traffic phase reports the actual second serving frequency.
for phase in ['starting','download','download_complete','upload','upload_complete','complete']:
 rows=[s for s in samples if s.get('test',{}).get('phase')==phase];check(bool(rows))
 for row in [rows[0],rows[-1]]:
  out,_=run(row['arfcn'],row['nr_ca'],row['rf']);check(out['network']['nr_ca_active'] is True and out['network']['nr_ca_count']==2)
save('expected-live-output',run()[0])
print('PASS: serving/neighbor separation, role consistency, idle, malformed/unsupported queries, absent metrics, detailed NR CA layout, all captured speedtest phases')
