from pathlib import Path
import json
import subprocess
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
class DrawProfiler(unittest.TestCase):
    def test_nested_exclusive_wrap_sampling_and_disabled(self):
        with tempfile.TemporaryDirectory() as tmp:
            exe=Path(tmp)/'profiler'
            subprocess.run(['cc','-O2','-std=gnu99','-Wall','-Wextra','-Werror',
                '-I'+str(ROOT/'userspace/ports'),str(ROOT/'tests/poke_draw_profile.c'),'-o',str(exe)],check=True)
            off=subprocess.run([str(exe),'off'],capture_output=True,text=True,check=True)
            self.assertEqual(off.stderr,'')
            for mode,valid in [('valid',True),('bad',False),('pmu',True)]:
                result=subprocess.run([str(exe),mode],capture_output=True,text=True,check=True)
                p=json.loads(result.stderr.split('POKE_DRAW_PROFILE ',1)[1])
                self.assertEqual(p['valid'],valid)
                if valid:
                    self.assertEqual(sum(p['exclusive_ticks'].values())+p['residual_ticks'],p['frame_ticks'])
                    self.assertEqual(p['sampled_draws'],2)
                    if mode=='pmu':
                        counters=p['phase_pmu']
                        for event,total in counters['totals'].items():
                            self.assertEqual(sum(v[event] for v in counters['exclusive'].values())+
                                             counters['residual'][event],total)
                    else:
                        self.assertNotIn('phase_pmu',p)
