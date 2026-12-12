import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('profile_analysis',ROOT/'scripts/analyze-poke-profile.py')
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
class ProfileAnalysis(unittest.TestCase):
    def outer(self):
        return dict(valid=True,measured_completed=10,steady_span_ns=210,frame_total_ns=200,
            unattributed_ns=30,between_frame_ns=10,
            phase_ns=dict(render=120,checksum=20,blit=30,skipped=None),
            phase_samples=dict(render=10,checksum=10,blit=10,skipped=0))
    def test_rejects_broken_or_incomplete_accounting(self):
        for field,value in [('valid',False),('measured_completed',0),('frame_total_ns',201),('between_frame_ns',11)]:
            p=self.outer();p[field]=value
            with self.assertRaises(ValueError):m.summarize('POKE_PROFILE',p)
        p=self.outer();p['phase_samples']['render']=11
        with self.assertRaises(ValueError):m.summarize('POKE_PROFILE',p)
    def test_skipped_phases_and_exclusive_partition(self):
        s=m.summarize('POKE_PROFILE',self.outer())
        self.assertNotIn('skipped',[x['name'] for x in s['phases']])
        self.assertAlmostEqual(sum(x['percent'] for x in s['phases']),100)
        p=dict(valid=True,sampled_draws=2,ticks_per_second=50_000_000,frame_ticks=1000,
            residual_ticks=100,exclusive_ticks=dict(setup=200,sprites=700),calls=dict(setup=2,sprites=8))
        m.summarize('POKE_DRAW_PROFILE',p)
        p['exclusive_ticks']['sprites']=701
        with self.assertRaises(ValueError):m.summarize('POKE_DRAW_PROFILE',p)
    def test_echo_does_not_create_report_and_case_is_retained(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/'log'
            p.write_text('~ # echo POKE_PROFILE {}\r\nPROFILE_CASE_BEGIN=RENDER\r\nPOKE_PROFILE '+json.dumps(self.outer())+'\r\n')
            result=m.reports(p);self.assertEqual(len(result),1);self.assertEqual(result[0][2],'RENDER')
    def test_phase_pmu_rates_accounting_and_empty_phase(self):
        totals=dict(cycles=200,instructions=100,icache_misses=10,dcache_misses=8,
            instruction_refills=12,branch_misses=4,loads=40,stores=20,uncached=8)
        half={k:v//2 for k,v in totals.items()}
        counters=dict(scope='all_privilege_modes',totals=totals,
            exclusive=dict(sprites=half,empty={k:0 for k in totals}),residual=dict(half))
        p=dict(sampled_draws=2,phase_pmu=counters)
        result=m.summarize_phase_pmu(p)
        active,empty=result['phases']
        self.assertEqual(active['cpi'],2)
        self.assertEqual(active['per_sampled_draw']['instructions'],25)
        self.assertAlmostEqual(active['dcache_events_per_1000_cached_requests'],8000/52)
        self.assertIsNone(empty['cpi'])
        self.assertIsNone(empty['dcache_events_per_1000_cached_requests'])
        counters['residual']['cycles']+=1
        with self.assertRaisesRegex(ValueError,'accounting mismatch'):
            m.summarize_phase_pmu(p)
