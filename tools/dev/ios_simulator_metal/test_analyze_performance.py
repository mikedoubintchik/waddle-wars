import copy
import json
import unittest
from analyze_performance import analyze, MARKER

START = 1_800_000_000_000_000


def fixture():
    rows = [
        {'event': 'boot', 'process_start_us': START, 'simulator': False, 'driver': 'metal', 'renderer': 'mobile', 'adapter': 'Apple GPU', 'tick_us': 100000},
        {'event': 'menu_ready', 'tick_us': 2000000},
        {'event': 'quality', 'tick_us': 2100000, 'window': [1170, 2532], 'backing': [1170, 2532], 'target': [1170, 2532], 'logical': [800, 1731.28], 'scale_3d': 1., 'msaa_actual': 2, 'quality': 'high', 'shadow': 'high', 'msaa': '4x', 'particles': 'high'},
        {'event': 'route', 'tick_us': 2200000},
        {'event': 'state', 'tick_us': 5000000, 'scene': 'runner', 'live': True, 'build': True, 'running': True, 'paused': False, 'cover': False, 'recovery': False, 'distance': 1.},
        {'event': 'perf', 'tick_us': 7500000, 'metric': 'frame_post_draw_interval_ms', 'n': 120, 'warmup': 30, 'start_tick_us': 5500000, 'end_tick_us': 7500000, 'start_wall_us': START + 5500000, 'sum_ms': 2000., 'p50_ms': 16., 'p95_ms': 18., 'max_ms': 20., 'distance_start': 2., 'distance_end': 20., 'quality_ok': True, 'live_only': True},
    ]
    for i, r in enumerate(rows):
        r.update(v=1, seq=i, wall_us=START + r['tick_us'])
    return rows


def run(rows, extra='', fresh=True, anchor=None):
    raw=('\n'.join(MARKER + json.dumps(r) for r in rows) + '\n' + extra).encode()
    return analyze(raw, anchor, fresh)


class AnalysisTests(unittest.TestCase):
    def test_clean_full_quality_native_run(self):
        result=run(fixture());self.assertTrue(result['accepted'], result)
        self.assertEqual(result['process_to_live_ms'],5000)
        self.assertEqual(result['menu_to_live_ms'],3000)

    def test_slow_cold_launch_not_saved_by_fast_frames(self):
        r=fixture();r[0]['process_start_us']-=11000000
        self.assertIn('cold_launch_exceeds_15_seconds_or_unknown',run(r)['reasons'])

    def test_slow_frame_quantile_fails(self):
        r=fixture();p=r[-1];p.update(p95_ms=34.,max_ms=40.,sum_ms=2100.,end_tick_us=7600000,tick_us=7600000,wall_us=START+7600000)
        self.assertIn('live_frame_p95_exceeds_33_4_ms',run(r)['reasons'])

    def test_insufficient_frames_and_bad_quantiles_fail(self):
        for change in [{'n':119},{'warmup':29},{'p50_ms':30.},{'sum_ms':10.},{'max_ms':float('nan')},{'n':120.5},{'distance_end':1.}]:
            with self.subTest(change=change):
                r=fixture();r[-1].update(change);self.assertFalse(run(r)['accepted'])

    def test_errors_crashes_and_recovery_fail_without_copying_text(self):
        for line in ['ERROR: private-provider-detail','SCRIPT ERROR: failed','[ERROR] failed','EXC_BAD_ACCESS','SIGABRT']:
            result=run(fixture(),line);self.assertFalse(result['accepted']);self.assertNotIn('private-provider-detail',json.dumps(result))
        r=fixture();r[4]['recovery']=True;self.assertFalse(run(r)['accepted'])

    def test_timestamp_omission_reset_and_truncation_fail(self):
        for key in ['tick_us','wall_us','seq']:
            r=fixture();del r[-1][key];self.assertFalse(run(r)['accepted'])
        r=fixture();r[-1]['wall_us']-=1000000;self.assertFalse(run(r)['accepted'])
        self.assertFalse(run(fixture()[1:])['accepted'])
        self.assertFalse(run(fixture(),MARKER+'{"event":')['accepted'])

    def test_launch_anchor_and_freshness_are_required(self):
        r=fixture();r[0]['process_start_us']=0
        self.assertFalse(run(r)['accepted']);self.assertTrue(run(r,anchor=START)['accepted'])
        self.assertFalse(run(fixture(),fresh=False)['accepted'])
        self.assertFalse(run(fixture(),anchor=START-1)['accepted'])

    def test_quality_and_actual_target_cannot_be_faked_by_requested_settings(self):
        for change in [{'scale_3d':.5},{'target':[585,1266]},{'shadow':'off'},{'msaa_actual':0},{'particles':'medium'},{'quality':'medium'}]:
            with self.subTest(change=change):
                r=fixture();r[2].update(change);self.assertFalse(run(r)['accepted'])
        r=fixture();r[-1]['quality_ok']=False;self.assertFalse(run(r)['accepted'])

    def test_overlapping_or_nonlive_samples_fail(self):
        r=fixture();p=copy.deepcopy(r[-1]);p.update(seq=6,tick_us=8000000,wall_us=START+8000000);r.append(p)
        self.assertFalse(run(r)['accepted'])
        r=fixture();s=copy.deepcopy(r[4]);s.update(seq=5,tick_us=6500000,wall_us=START+6500000,paused=True,live=False);r.insert(5,s);r[-1]['seq']=6
        self.assertFalse(run(r)['accepted'])


if __name__ == '__main__':
    unittest.main()
