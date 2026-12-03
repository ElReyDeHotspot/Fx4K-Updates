import json,os,subprocess,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
class Readback(unittest.TestCase):
    def run_status(self,failed=False):
        with tempfile.TemporaryDirectory() as directory:
            r=Path(directory);(r/'sim-readback.sh').write_text((ROOT/'runtime/sim-readback.sh').read_text())
            script=r'''. "$SOURCE"
sim_rpc(){
 case "$2" in
 get_all_slots_info) echo '{"slots_info":[{"slot":1,"card_state":0,"sim_state":0,"sim_status":0},{"slot":2,"card_state":0,"sim_state":0,"sim_status":0}]}' ;;
 get_active_slot) echo '{"slot":0}';;
 get_priority_sim) echo '{"imsi":""}';;
 get_switch_mode) echo '{"mode":0}';;
 get_switch_status) echo '{"sim_switch_status":1}';;
 getAutoSelectSimFlag) echo '{"statusCode":201,"autoSelectSimFlag":0,"runNextBoot":0}';;
 *) echo '{}';; esac
}
modem2_cli(){
 [ "$NATIVE_FAILED" = 0 ] || return 1
 if [ "$1" = sim_mgr_get_active_slot ];then echo 'cmd_sim_mgr_get_active_slot returned 0 (success)';echo 'Active Slot: [1]';return;fi
 read -r slot;echo 'cmd_sim_mgr_get_slot_info returned 0 (success)'
 if [ "$slot" = 1 ];then printf 'card_state:2:[PRESENT]\nsim_status:[1]:[ACTIVE]\nsim_state:[3]:[SIM_READY]\nwwan_state:[5][CONNECTED]\n';
 else printf 'card_state:1:[ABSENT]\nsim_status:[0]:[INACTIVE]\nsim_state:[2]:[SIM_NOT_FOUND]\nwwan_state:[3][IDLE]\n';fi
}
sim_native_status
'''
            return json.loads(subprocess.check_output(['sh','-c',script],env=dict(os.environ,SOURCE=str(ROOT/'runtime/sim-native.sh'),QM_ROOT=directory,NATIVE_FAILED='1' if failed else '0')))
    def test_stale_web_cache_reconciles_only_with_coherent_native_card(self):
        status=self.run_status()
        self.assertFalse(status['switching']);self.assertEqual(status['active_slot'],1)
        self.assertEqual(status['state_source'],'modem-readback')
        self.assertTrue(status['slots'][0]['selectable']);self.assertTrue(status['slots'][0]['connected'])
    def test_no_native_readback_does_not_invent_a_completed_switch(self):
        status=self.run_status(failed=True)
        self.assertTrue(status['switching']);self.assertIsNone(status['active_slot'])
if __name__=='__main__':unittest.main()
