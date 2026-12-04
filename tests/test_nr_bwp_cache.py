"""Exercise configuration retention across live poll sequences and invalidations."""
import copy,json,subprocess,unittest
from pathlib import Path
from test_nr_bwp import CACHE,RADIO,enrich,merge
ROOT=Path(__file__).resolve().parents[1]

class CacheLifecycle(unittest.TestCase):
 def setUp(self):
  self.radio=copy.deepcopy(RADIO);self.radio['nr_cell'].update(cell_id=123456,tac=123)
  self.identity={'slot':1,'iccid':'test-physical'};self.previous=None
 def step(self,now,config=CACHE,radio=None,mono=None,boot='boot-one'):
  args=['jq','--argjson','config',json.dumps(config),'--argjson','previous',json.dumps(self.previous),
    '--argjson','identity',json.dumps(self.identity),'--argjson','now',str(now),
    '--argjson','mono',str(now if mono is None else mono),'--arg','boot',boot,'-f',str(ROOT/'runtime/nr-bwp-cache.jq')]
  self.previous=json.loads(subprocess.check_output(args,input=json.dumps(self.radio if radio is None else radio).encode()))
  return self.previous['effective']
 def test_unchanged_report_survives_minutes_of_matching_polls(self):
  for now in range(125,306,5):
   config=self.step(now);self.assertEqual(config['timestamp'],123);self.assertEqual(config['validated_at'],now)
   status=merge(enrich(config,self.radio,now));self.assertEqual(status['network']['total_bandwidth_mhz'],120)
   self.assertEqual([c['band'] for c in status['network']['carrier_components']],['N25','N41','N41'])
   self.assertTrue(all(c['rsrp'] is None for c in status['network']['carrier_components'][1:]))
 def test_stale_report_cannot_initialize_a_session(self):
  self.assertIsNone(self.step(250));self.assertIsNone(self.step(255))
 def test_polling_gap_invalidates_old_report(self):
  self.step(125);self.assertIsNone(self.step(150));self.assertIsNone(self.step(155))
 def test_idle_and_reconnect_cannot_reuse_old_configuration(self):
  self.step(125);idle=copy.deepcopy(self.radio);idle['nr_carriers']['rrc_state']='idle'
  self.assertIsNone(self.step(130,radio=idle));self.assertIsNone(self.step(135))
  fresh={**CACHE,'timestamp':136};self.assertIsNotNone(self.step(140,config=fresh))
 def test_changed_sim_rejects_previous_report(self):
  for field,value in [('slot',2),('iccid','test-esim')]:
   self.setUp();self.step(125);self.identity[field]=value;self.assertIsNone(self.step(130))
 def test_changed_primary_identity_invalidates_even_with_same_frequency(self):
  for field in ['pci','cell_id','tac']:
   self.setUp();self.step(125);self.radio['nr_cell'][field]+=1;self.assertIsNone(self.step(130))
 def test_serving_set_change_and_return_cannot_resurrect_old_report(self):
  self.step(125);self.radio['nr_carriers']['serving_arfcns'].pop();self.assertIsNone(self.step(130))
  self.radio['nr_carriers']['serving_arfcns'].append(530190);self.assertIsNone(self.step(135))
 def test_changed_primary_width_invalidates_secondary_configuration(self):
  self.step(125);self.radio['rf'][0]['bandwidth']=30;self.assertIsNone(self.step(130))
 def test_frequency_order_does_not_invalidate(self):
  self.step(125);self.radio['nr_carriers']['serving_arfcns'].reverse();self.assertIsNotNone(self.step(130))
 def test_boot_monotonic_and_wall_clock_resets_invalidate(self):
  for kwargs in [{'boot':'boot-two'},{'mono':1},{'now':124}]:
   self.setUp();self.step(125);self.assertIsNone(self.step(**({'now':150}|kwargs)))
 def test_query_failure_and_missing_report_clear_details(self):
  self.step(125);self.assertIsNone(self.step(130,config=None));self.assertIsNone(self.step(135))
  self.setUp();self.step(125);self.radio['nr_carriers']['available']=False;self.assertIsNone(self.step(130))
 def test_new_report_updates_width_instead_of_retaining_old(self):
  self.step(125);new=copy.deepcopy(CACHE);new['timestamp']=128;new['cells'][1]['bandwidth_prb']=273
  config=self.step(130,config=new);status=merge(enrich(config,self.radio,130))
  self.assertEqual(status['network']['total_bandwidth_mhz'],170)
 def test_bad_new_report_does_not_fall_back_to_old(self):
  self.step(125);bad=copy.deepcopy(CACHE);bad['timestamp']=128;bad['cells'].append(bad['cells'][0])
  self.assertIsNone(self.step(130,config=bad));self.assertIsNone(self.step(135))
 def test_validation_does_not_bypass_consumer_expiry(self):
  config=self.step(125);self.assertFalse(enrich(config,self.radio,150)['nr_configuration']['available'])
 def test_report_age_has_absolute_bound(self):
  self.step(125);self.previous.update(checked_at=86525,checked_mono=86525)
  self.assertIsNone(self.step(86530))

if __name__=='__main__':unittest.main()
