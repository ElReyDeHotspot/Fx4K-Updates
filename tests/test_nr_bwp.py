"""Fresh NR configuration must match current serving identity before enrichment."""
import copy
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[1]
FIX=ROOT/'tests/fixtures'
CACHE={'timestamp':123,'cells':[
    {'arfcn':389070,'pci':855,'band_enum':283,'scs_khz':15,'bandwidth_prb':106},
    {'arfcn':507870,'pci':120,'band_enum':259,'scs_khz':30,'bandwidth_prb':133},
    {'arfcn':530190,'pci':120,'band_enum':259,'scs_khz':30,'bandwidth_prb':133},
]}
RADIO={'available':True,'rf':[{'technology':'NR','band':'N25','arfcn':389070,'bandwidth':20}],
       'nr_cell':{'arfcn':389070,'pci':855,'rsrp':-100,'rsrq':-13,'sinr':2},
       'signal':{},'lte_ca':{'available':False,'secondary':[]},'vendor_ca':[],
       'nr_carriers':{'available':True,'rrc_state':'connected','serving_arfcns':[389070,507870,530190],'details':[]},
       'thermals':[],'diagnostics':{}}

def enrich(cache, radio=None, now=125):
    return json.loads(subprocess.check_output(['jq','--argjson','config',json.dumps(cache),'--argjson','now',str(now),
      '--slurpfile','enums',str(FIX/'nas-enums.json'),'-f',str(ROOT/'runtime/nr-bwp-merge.jq')],input=json.dumps(radio or RADIO).encode()))

def merge(radio):
    return json.loads(subprocess.check_output(['jq','--argjson','radio',json.dumps(radio),'--argjson','five','{}',
      '-f',str(ROOT/'runtime/radio-merge.jq'),str(FIX/'status-base.json')]))

class NrConfiguration(unittest.TestCase):
    def test_observed_three_carrier_configuration(self):
        result=merge(enrich(CACHE))
        carriers=result['network']['carrier_components']
        self.assertEqual([(c['band'],c['bandwidth_mhz'],c['pci']) for c in carriers], [('N25',20,855),('N41',50,120),('N41',50,120)])
        self.assertEqual(result['network']['total_bandwidth_mhz'],120)
        self.assertTrue(result['network']['total_bandwidth_complete'])
        self.assertFalse(result['nr_carrier_aggregation']['activation_detail_reported'])
        self.assertEqual(result['nr_carrier_aggregation']['bandwidth_basis'],'configured-serving-channels')
        self.assertTrue(all(c['rsrp'] is None for c in carriers[1:]))

    def test_missing_stale_future_and_empty_cache(self):
        for cache in [None,{}, {**CACHE,'timestamp':100},{**CACHE,'timestamp':130},{**CACHE,'cells':[]}]:
            result=merge(enrich(cache))
            self.assertIsNone(result['network']['total_bandwidth_mhz'])
            self.assertTrue(all(c['pci'] is None for c in result['network']['carrier_components'][1:]))

    def test_same_frequency_different_primary_pci_rejected(self):
        cache=copy.deepcopy(CACHE);cache['cells'][0]['pci']=854
        self.assertFalse(enrich(cache)['nr_configuration']['available'])

    def test_duplicate_frequency_rejected(self):
        cache=copy.deepcopy(CACHE);cache['cells'].append(cache['cells'][0])
        self.assertFalse(enrich(cache)['nr_configuration']['available'])

    def test_non_serving_configuration_is_not_added(self):
        cache=copy.deepcopy(CACHE);cache['cells'][2]['arfcn']=999999
        carriers=merge(enrich(cache))['network']['carrier_components']
        self.assertEqual([c['earfcn'] for c in carriers],[389070,507870,530190])
        self.assertIsNone(carriers[2]['bandwidth_mhz'])

    def test_unknown_prb_keeps_band_and_pci_but_no_width(self):
        cache=copy.deepcopy(CACHE);cache['cells'][1]['bandwidth_prb']=132
        cell=merge(enrich(cache))['network']['carrier_components'][1]
        self.assertEqual((cell['band'],cell['pci']),('N41',120))
        self.assertIsNone(cell['bandwidth_mhz'])

if __name__=='__main__': unittest.main()
