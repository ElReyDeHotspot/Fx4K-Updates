import copy,json,subprocess,unittest
from pathlib import Path
DECODER=Path(__file__).resolve().parents[1]/'runtime/uim-slots-decode.jq'
def le(n):return list(n.to_bytes(4,'little'))
def card(present,active):return le(present)+le(active)+[1,0]
SLOTS={'success':True,'tlvs':[{'type':16,'data':[2]+card(2,1)+card(1,0)},
 {'type':17,'data':[2]+le(2)+[0,0,0]+le(2)+[0,0,0]}]}
MISSING={'success':False,'tlvs':[]}
def run(slots,mapping=MISSING):
    return subprocess.run(['jq','-n','--argjson','slots',json.dumps([slots]),'--argjson','mapping',json.dumps([mapping]),'-f',str(DECODER)],text=True,capture_output=True)
class UimSlots(unittest.TestCase):
    def test_live_supported_status_can_replace_unavailable_mapping_query(self):
        result=run(SLOTS);self.assertEqual(result.returncode,0,result.stderr)
        value=json.loads(result.stdout);self.assertEqual(value['mapping'],[1]);self.assertEqual(value['mapping_source'],'active-slot-status')
        self.assertFalse(value['slots'][0]['is_euicc']);self.assertTrue(value['slots'][0]['present'])
    def test_explicit_mapping_is_validated(self):
        result=run(SLOTS,{'success':True,'tlvs':[{'type':16,'data':[1]+le(1)}]})
        self.assertEqual(json.loads(result.stdout)['mapping'],[1])
    def test_ambiguous_active_slots_fail_closed(self):
        value=copy.deepcopy(SLOTS);value['tlvs'][0]['data']=[2]+card(2,1)+card(2,1)
        self.assertNotEqual(run(value).returncode,0)
    def test_truncated_arrays_and_duplicate_fields_fail_closed(self):
        for index in [0,1]:
            for n in range(len(SLOTS['tlvs'][index]['data'])):
                value=copy.deepcopy(SLOTS);value['tlvs'][index]['data']=value['tlvs'][index]['data'][:n]
                self.assertNotEqual(run(value).returncode,0,(index,n))
        value=copy.deepcopy(SLOTS);value['tlvs'].append(value['tlvs'][0]);self.assertNotEqual(run(value).returncode,0)
    def test_euicc_type_is_preserved_not_mislabeled_physical(self):
        value=copy.deepcopy(SLOTS);value['tlvs'][1]['data'][7]=1
        self.assertTrue(json.loads(run(value).stdout)['slots'][0]['is_euicc'])
if __name__=='__main__':unittest.main()
