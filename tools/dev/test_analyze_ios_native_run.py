#!/usr/bin/env python3
import json
import unittest
from analyze_ios_native_run import analyze, RUNNER, BASELINE_MOUSE_DIAGNOSTIC


def line(tick, pid=123, **extra):
    row = {'tick_ms': tick, 'frame': tick // 10, 'busy': False, 'presenting': False,
           'recovery': False, 'ios': True, 'scene': RUNNER, 'build_finished': True,
           'running': True, 'distance': tick / 100, 'renderer': 'gl_compatibility', 'scale_3d': 1.0}
    row.update(extra)
    return f'2026-10-15 12:00:{tick//1000:02d}.000 I WaddleRevenueCatTest[{pid}:abc] [native_run_trace] '+json.dumps(row)


def start():
    return line(1000, scene='res://scenes/ui/main_menu.tscn', autoroute='Game.start_runner', distance=0, running=False, build_finished=False)


def report(lines, **kwargs):
    return analyze([('test.log', '\n'.join(lines).encode())], 123, **kwargs)


class NativeRunAnalysis(unittest.TestCase):
    def test_three_real_moving_observations_pass(self):
        result = report([start(), line(2000), line(3000), line(4000)])
        self.assertTrue(result['accepted'])
        self.assertEqual(result['route_to_first_running_ready_ms'], 1000)
        self.assertEqual(result['route_to_movement_verified_ms'], 3000)
        self.assertEqual(len(result['movement_evidence']), 3)

    def test_real_failure_shape_build_complete_under_recovery_fails(self):
        result = report([start()]+[line(t, busy=True, presenting=True, recovery=True, running=False, distance=0) for t in (2000,3000,4000)])
        self.assertFalse(result['accepted'])
        self.assertIn('recovery_observed', result['reasons'])
        self.assertEqual(result['movement_evidence'], [])

    def test_build_finished_without_presentation_or_movement_never_passes(self):
        for flags in [{'busy': True}, {'presenting': True}, {'running': False}, {'build_finished': False}, {'distance': 0}, {'ios': False}]:
            with self.subTest(flags=flags):
                self.assertFalse(report([start()]+[line(t, **flags) for t in (2000,3000,4000)])['accepted'])

    def test_three_points_require_two_strict_increases(self):
        self.assertFalse(report([start()]+[line(t, distance=1) for t in (2000,3000,4000)])['accepted'])
        self.assertFalse(report([start(),line(2000),line(3000,distance=1),line(4000)])['accepted'])

    def test_large_observation_gap_does_not_bridge_movement(self):
        result = report([start(),line(2000),line(13000),line(14000)])
        self.assertFalse(result['accepted'])
        self.assertEqual(result['movement_gaps'][0]['gap_ms'], 11000)

    def test_intervening_not_running_breaks_sequence(self):
        self.assertFalse(report([start(),line(2000),line(3000,running=False),line(4000),line(5000)])['accepted'])

    def test_other_pid_cannot_supply_missing_movement_or_errors(self):
        result = report([start(),line(2000),line(3000,pid=456),line(4000,pid=456)])
        self.assertFalse(result['accepted'])
        result = report([start(),line(2000),line(3000),line(4000),'2026-10-15 12:00:05.000 E WaddleRevenueCatTest[456:a] ERROR: unrelated'])
        self.assertTrue(result['accepted'])

    def test_duplicate_overlapping_log_does_not_make_three_observations(self):
        raw='\n'.join([start(),line(2000)]).encode()
        result=analyze([('a.log',raw),('b.log',raw)],123)
        self.assertFalse(result['accepted'])
        self.assertEqual(result['trace_observations'],2)

    def test_late_capture_is_not_cold_start_proof(self):
        result=report([line(2000),line(3000),line(4000)])
        self.assertFalse(result['accepted'])
        self.assertEqual(len(result['movement_evidence']),3)
        self.assertIn('pre_route_start_observation_missing',result['reasons'])

    def test_error_after_movement_still_fails_without_leaking_message(self):
        result=report([start(),line(2000),line(3000),line(4000),'2026-10-15 12:00:05.000 I WaddleRevenueCatTest[123:a] ERROR: secret=do-not-copy'])
        self.assertEqual(result['status'],'failed')
        self.assertNotIn('do-not-copy',json.dumps(result))

    def test_sdk_warning_at_error_log_level_is_not_engine_error(self):
        warning='2026-10-15 12:00:01.500 E WaddleRevenueCatTest[123:a] [bundle:configure] WARN: Using a Test Store API key.'
        result=report([start(),warning,line(2000),line(3000),line(4000)])
        self.assertTrue(result['accepted'])
        self.assertEqual(result['errors'],[])

    def test_actual_display_server_error_keeps_overall_failure(self):
        error='2026-10-15 12:00:01.500 E WaddleRevenueCatTest[123:a] [bundle:ERROR] display_server.cpp: mouse_get_position(): Mouse is not supported.'
        result=report([start(),error,line(2000),line(3000),line(4000)])
        self.assertFalse(result['accepted'])
        self.assertTrue(result['movement_criterion_passed'])
        self.assertEqual(len(result['errors']),1)

    def test_explicit_exact_baseline_diagnostic_is_still_reported_not_log_clean(self):
        error='2026-10-15 12:00:01.500 E WaddleRevenueCatTest[123:a] [bundle:ERROR] '+BASELINE_MOUSE_DIAGNOSTIC
        logs=[start(),error,line(2000),line(3000),line(4000)]
        self.assertFalse(report(logs)['accepted'])
        result=report(logs,allow_baseline_mouse_diagnostic=True)
        self.assertTrue(result['accepted'])
        self.assertEqual(result['status'],'passed_with_known_diagnostic')
        self.assertEqual(result['error_count'],1)
        self.assertFalse(result['log_clean'])
        self.assertEqual(result['blocking_error_count'],0)
        altered=[x.replace('cpp:536','cpp:537') for x in logs]
        self.assertFalse(report(altered,allow_baseline_mouse_diagnostic=True)['accepted'])

    def test_movement_before_route_is_not_route_success(self):
        logs=[line(1000,scene='res://scenes/ui/main.tscn'),line(2000),line(3000),line(4000),line(5000,autoroute='Game.start_runner')]
        self.assertIn('movement_precedes_runner_route',report(logs)['reasons'])

    def test_recovery_after_movement_still_fails(self):
        self.assertFalse(report([start(),line(2000),line(3000),line(4000),line(5000,recovery=True)])['accepted'])

    def test_missing_flags_and_nonfinite_distance_rejected(self):
        raw=json.loads(line(2000).split('[native_run_trace] ')[1]);del raw['recovery']
        malformed='2026-10-15 12:00:02.000 I WaddleRevenueCatTest[123:a] [native_run_trace] '+json.dumps(raw)
        result=report([start(),malformed,line(3000),line(4000),line(5000)])
        self.assertFalse(result['accepted'])
        self.assertTrue(result['malformed'])
        self.assertFalse(report([start(),line(2000,distance=float('nan')),line(3000),line(4000)])['accepted'])

    def test_profile_request_is_not_activation(self):
        result=report([start(),'2026-10-15 12:00:01.500 I WaddleRevenueCatTest[123:a] [simulator_raster] explicit_debug_profile scale=0.5',line(2000),line(3000),line(4000)])
        self.assertFalse(result['profile_activation_observed'])
        self.assertEqual(result['profile_evidence'][0]['kind'],'requested_only')

    def test_profile_activation_and_stage_are_allowlisted(self):
        profile={'profile':'ios-simulator-software-raster','scale':.5,'backing_size':[750,1334],'target_size':[375,667],'secret':'omit','settings':{'display/msaa':'off','token':'omit'}}
        result=report([start(),'2026-10-15 12:00:01.500 I WaddleRevenueCatTest[123:a] [simulator_raster] activated '+json.dumps(profile),'2026-10-15 12:00:01.600 I WaddleRevenueCatTest[123:a] [runner_load_qa] stage=initial_visual_done elapsed_ms=5432 frame=90',line(2000),line(3000),line(4000)])
        self.assertTrue(result['profile_activation_observed'])
        self.assertEqual(result['runner_stages'][0]['elapsed_ms'],5432)
        self.assertNotIn('omit',json.dumps(result))

    def test_unprefixed_lines_never_silently_attributed(self):
        raw='\n'.join(x.split('[native_run_trace]')[1] for x in [start(),line(2000),line(3000)])
        result=analyze([('no-pid.log',raw.encode())],123)
        self.assertFalse(result['accepted'])
        self.assertEqual(result['trace_observations'],0)

    def test_manual_grounded_button_route_supported(self):
        first=line(1000,scene='res://scenes/ui/main_menu.tscn')
        pressed=line(1500,scene='res://scenes/ui/main_menu.tscn',pressed=['WADDLE RUN'])
        result=report([first,pressed,line(2000),line(3000),line(4000)])
        self.assertTrue(result['accepted'])
        self.assertEqual(result['runner_route_start']['basis'],'pressed_waddle_run_observed')

    def test_real_setup_boundary_fallback_is_explicit_estimate(self):
        first=line(1000,scene='res://scenes/ui/main_menu.tscn')
        stage='2026-10-15 12:00:01.500 I WaddleRevenueCatTest[123:a] [runner_load_qa] stage=ready_start elapsed_ms=0 frame=150'
        result=report([first,stage,line(2000),line(3000),line(4000)])
        self.assertTrue(result['accepted'])
        self.assertEqual(result['runner_route_start']['basis'],'runner_ready_start_clock_estimate')
        self.assertEqual(result['runner_route_start']['tick_ms'],1500)

    def test_router_basename_route_supported(self):
        first=line(1000,scene='res://scenes/ui/main_menu.tscn')
        route='2026-10-15 12:00:01.500 I WaddleRevenueCatTest[123:a] [router_load_qa] stage=deadline_started scene=runner.tscn tick_ms=1500 frame=150'
        result=report([first,route,line(2000),line(3000),line(4000)])
        self.assertTrue(result['accepted'])
        self.assertEqual(result['route_to_first_running_ready_ms'],500)

    def test_multiple_routes_are_not_single_cold_run(self):
        result=report([start(),line(2000),line(3000),line(4000),line(5000,autoroute='Game.start_runner')])
        self.assertFalse(result['accepted'])
        self.assertIn('multiple_runner_routes_in_selected_pid',result['reasons'])

    def test_monotonic_frames_required(self):
        result=report([start(),line(2000,frame=500),line(3000,frame=500),line(4000,frame=500)])
        self.assertFalse(result['accepted'])


if __name__=='__main__':unittest.main()
