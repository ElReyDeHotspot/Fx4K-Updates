"""Exercise physical routing with fake GPIO, mapping, card state and native commands."""
import json,os,subprocess,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]

class PhysicalReturn(unittest.TestCase):
    def run_case(self,slot=1,route=1,mapping=2,**extra):
        with tempfile.TemporaryDirectory() as directory:
            r=Path(directory);(r/'sim-readback.sh').write_text('')
            (r/'gpio').write_text(str(route));(r/'mapping').write_text(str(mapping));(r/'power').write_text('1')
            env=dict(os.environ,QM_ROOT=str(r),QM_RUN=str(r),QM_PHYSICAL_GPIO=str(r/'gpio'),SOURCE=str(ROOT/'runtime/physical-return.sh'),TARGET=str(slot),**extra)
            script=r'''. "$SOURCE"
sleep(){ :; }
physical_manual_ready(){ [ "${AUTO_MODE:-0}" = 0 ]; }
esim_write(){ printf '%s:%s\n' "$1" "$3" >> "$QM_RUN/progress"; }
esim_guide_write(){ :; }
esim_run(){ shift; "$@" > "$QM_RUN/esim-output" 2>&1; }
nwcli(){
  route=$(cat "$QM_PHYSICAL_GPIO");mapping=$(cat "$QM_RUN/mapping")
  printf '%s\n' "$*" >> "$QM_RUN/calls"
  case "$2" in
  uim_power_down) echo 0 > "$QM_RUN/power";;
  switch_slot) read -r logical;read -r target
    if [ "${BAD_MAP:-0}" != 1 ];then echo "$target" > "$QM_RUN/mapping";fi
    if [ "$target" = "$mapping" ];then echo 'Error: 26 - QMI_ERR_NO_EFFECT';return 1;fi;;
  uim_power_up|uim_power_up_esim)
    if [ "${FAIL_POWER:-0}" = 1 ] && [ "$route" = 0 ];then echo 'Error: physical power failed';return 1;fi
    echo 1 > "$QM_RUN/power";;
  *) echo 'Error: unexpected native command';return 1;; esac
  echo Success
}
sim_uim_readback(){
  route=$(cat "$QM_PHYSICAL_GPIO");mapping=$(cat "$QM_RUN/mapping")
  jq -cn --argjson route "$route" --argjson mapping "$mapping" --argjson second "${SECOND_PRESENT:-1}" '
    {available:true,mapping:[$mapping],slots:[{slot:1,present:true,active:($mapping==1),is_euicc:false},
     {slot:2,present:($route==1 or $second==1),active:($mapping==2),is_euicc:($route==1)}]}'
}
sim_modem_slot(){
  route=$(cat "$QM_PHYSICAL_GPIO");mapping=$(cat "$QM_RUN/mapping");power=$(cat "$QM_RUN/power")
  ready=true
  [ "$power" = 1 ] && [ "$mapping" = "$1" ] || ready=false
  if [ "${FAIL_READY:-0}" = 1 ] && [ "$route" = 0 ];then ready=false;fi
  jq -cn --argjson slot "$1" --argjson ready "$ready" '{slot:$slot,present:true,active:$ready,ready:$ready,connected:$ready}'
}
esim_info="$QM_RUN/esim-info.json"
physical_return "$TARGET";rc=$?
jq -cn --argjson success "$([ "$rc" = 0 ] && echo true || echo false)" --arg message "$message" '{success:$success,message:$message}'
'''
            result=subprocess.run(['sh','-c',script],env=env,text=True,capture_output=True,timeout=10)
            self.assertEqual(result.returncode,0,result.stderr)
            reply=json.loads(result.stdout)
            return reply,(r/'gpio').read_text().strip(),(r/'mapping').read_text().strip(),(r/'calls').read_text() if (r/'calls').exists() else ''

    def test_explicit_physical_slot1_maps_before_power_up(self):
        result,route,mapping,calls=self.run_case()
        self.assertTrue(result['success'],result)
        self.assertEqual((route,mapping),('0','1'))
        self.assertEqual(calls.splitlines(),['qmi_idl uim_power_down','qmi_idl switch_slot','qmi_idl uim_power_up'])
        self.assertNotIn('uim_enable_esim',calls)

    def test_physical_slot2_remains_a_valid_target(self):
        result,route,mapping,calls=self.run_case(slot=2)
        self.assertTrue(result['success'],result)
        self.assertEqual((route,mapping),('0','2'))
        self.assertIn('uim_power_up',calls) # mapping NO_EFFECT still requires card power-up.

    def test_already_physical_has_no_mutating_commands(self):
        result,route,mapping,calls=self.run_case(route=0,mapping=1)
        self.assertTrue(result['success'])
        self.assertEqual(calls,'')

    def test_automatic_selection_does_not_race_physical_routing(self):
        result,route,mapping,calls=self.run_case(AUTO_MODE='1')
        self.assertFalse(result['success'])
        self.assertEqual((route,mapping,calls),('1','2',''))

    def test_absent_slot_keeps_working_slot(self):
        result,route,mapping,calls=self.run_case(slot=2,route=0,mapping=1,SECOND_PRESENT='0')
        self.assertFalse(result['success'])
        self.assertEqual((route,mapping,calls),('0','1',''))

    def test_rejected_power_restores_previous_route(self):
        result,route,mapping,calls=self.run_case(FAIL_POWER='1')
        self.assertFalse(result['success'])
        self.assertEqual((route,mapping),('1','2'))
        self.assertIn('previous route was restored',result['message'])
        self.assertIn('uim_power_up_esim',calls)

    def test_mapping_ack_without_postcondition_is_not_success(self):
        result,route,mapping,calls=self.run_case(BAD_MAP='1')
        self.assertFalse(result['success'])
        self.assertEqual((route,mapping),('1','2'))

    def test_readiness_timeout_is_failure_and_rolls_back(self):
        result,route,mapping,calls=self.run_case(FAIL_READY='1')
        self.assertFalse(result['success'])
        self.assertEqual((route,mapping),('1','2'))

if __name__=='__main__':unittest.main()
