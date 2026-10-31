#!/usr/bin/env python3
"""Strict, private-text-free analysis of one native iOS process's performance log."""
from __future__ import annotations
import argparse
import hashlib
import json
import math
from pathlib import Path
import re

MARKER = '[native_ios_perf] '
ERROR = re.compile(r'\b(?:SCRIPT ERROR|USER ERROR|ERROR|FATAL)\s*:|\[(?:ERROR|FATAL)\]|\b(?:SIGABRT|SIGSEGV|EXC_BAD_ACCESS|EXC_CRASH|Abort trap|Terminated due to signal)\b', re.I)
MAX_LAUNCH_MS = 15000.0
MAX_P95_MS = 33.4
MIN_FRAMES = 120
WARMUP_FRAMES = 30


def number(x):
    return type(x) in (int, float) and math.isfinite(x)


def integer(x):
    return type(x) is int and x >= 0


def quality_ok(q):
    dimensions = [q.get(k) for k in ('window', 'backing', 'target', 'logical')]
    if any(not isinstance(v, list) or len(v) != 2 or any(not number(x) or x <= 0 for x in v) for v in dimensions):
        return False
    return (q.get('scale_3d') == 1.0 and q.get('quality') == 'high' and q.get('shadow') == 'high'
            and q.get('msaa') == '4x' and q.get('particles') == 'high' and q.get('msaa_actual') == 2
            and q['target'] == q['backing'] == q['window'])


def live(s):
    return (s.get('scene') == 'runner' and s.get('live') is True and s.get('build') is True
            and s.get('running') is True and all(s.get(k) is False for k in ('paused', 'cover', 'recovery'))
            and number(s.get('distance')) and s['distance'] > 0)


def validate_performance(p):
    required = ['n', 'warmup', 'start_tick_us', 'end_tick_us', 'start_wall_us', 'sum_ms',
                'p50_ms', 'p95_ms', 'max_ms', 'distance_start', 'distance_end']
    if any(not number(p.get(k)) for k in required):
        return False
    if not integer(p['n']) or p['n'] < MIN_FRAMES or not integer(p['warmup']) or p['warmup'] < WARMUP_FRAMES:
        return False
    if p.get('metric') != 'frame_post_draw_interval_ms' or p.get('live_only') is not True or p.get('quality_ok') is not True:
        return False
    if not (0 < p['p50_ms'] <= p['p95_ms'] <= p['max_ms'] <= p['sum_ms']):
        return False
    span = (p['end_tick_us'] - p['start_tick_us']) / 1000
    if span <= 0 or abs(span - p['sum_ms']) > 0.01:
        return False
    if p['tick_us'] < p['end_tick_us'] or p['tick_us'] - p['end_tick_us'] > 1000000:
        return False
    if p['start_wall_us'] >= p['wall_us'] or abs((p['wall_us'] - p['start_wall_us']) / 1000 - span) > 1000:
        return False
    if not (p['distance_start'] >= 0 and p['distance_end'] > p['distance_start']):
        return False
    # Necessary nearest-rank quantile bounds; reject impossible claimed aggregates.
    n = p['n']
    lo50, lo95 = math.ceil(n * .5), math.ceil(n * .95)
    lower = (lo95 - lo50) * p['p50_ms'] + (n - lo95) * p['p95_ms'] + p['max_ms']
    upper = lo50 * p['p50_ms'] + (lo95 - lo50) * p['p95_ms'] + (n - lo95) * p['max_ms']
    return lower <= p['sum_ms'] + .01 and p['sum_ms'] <= upper + .01


def analyze(raw, process_start_unix_us=None, fresh_app_data=False):
    rows, problems, error_lines = [], [], []
    for line_no, line in enumerate(raw.decode('utf-8', errors='replace').splitlines(), 1):
        if ERROR.search(line):
            error_lines.append(line_no)
        if MARKER not in line:
            continue
        payload = line.split(MARKER, 1)[1]
        try:
            r = json.loads(payload, parse_constant=lambda _: None)
            if not isinstance(r, dict) or r.get('v') != 1 or not integer(r.get('seq')):
                raise ValueError()
            if any(not integer(r.get(k)) or r[k] <= 0 for k in ('tick_us', 'wall_us')):
                raise ValueError()
            if len((MARKER + payload).encode()) >= 900:
                raise ValueError()
            if rows and (r['seq'] != rows[-1]['seq'] + 1 or r['tick_us'] < rows[-1]['tick_us'] or r['wall_us'] < rows[-1]['wall_us']):
                raise ValueError()
            if not rows and r['seq'] != 0:
                raise ValueError()
            if rows and abs((r['wall_us'] - rows[0]['wall_us']) - (r['tick_us'] - rows[0]['tick_us'])) > 500000:
                raise ValueError()
            rows.append(r)
        except (ValueError, TypeError, KeyError):
            problems.append('invalid_or_missing_observer_timestamps_or_sequence')
    boot = [r for r in rows if r.get('event') == 'boot']
    if len(boot) != 1 or not rows or rows[0].get('event') != 'boot':
        problems.append('requires_one_complete_process_boot')
    b = boot[0] if len(boot) == 1 else {}
    if b.get('driver') != 'metal' or b.get('renderer') not in ('mobile', 'forward_plus') or not b.get('adapter'):
        problems.append('actual_metal_renderer_adapter_missing')
    anchor = process_start_unix_us if process_start_unix_us is not None else b.get('process_start_us')
    if not integer(anchor) or anchor <= 0 or not b or anchor > b['wall_us']:
        problems.append('valid_external_process_start_required')
        anchor = None
    if process_start_unix_us is not None and b.get('process_start_us') not in (0, process_start_unix_us):
        problems.append('conflicting_external_process_start')
    if not fresh_app_data:
        problems.append('fresh_app_data_not_attested')
    if error_lines:
        problems.append('process_log_has_errors_or_crash')
    if any(r.get('event') == 'fault' or r.get('recovery') is True for r in rows):
        problems.append('observer_fault_or_loading_recovery')
    states = [r for r in rows if r.get('event') == 'state']
    lives = [r for r in states if live(r)]
    first_live = lives[0] if lives else None
    if not first_live:
        problems.append('actual_unpaused_gameplay_missing')
    qualities = [r for r in rows if r.get('event') == 'quality']
    if first_live:
        before = [q for q in qualities if q['tick_us'] <= first_live['tick_us']]
        relevant = (before[-1:] if before else []) + [q for q in qualities if q['tick_us'] > first_live['tick_us']]
        if not relevant or not before or any(not quality_ok(q) for q in relevant):
            problems.append('full_quality_native_target_prerequisites_failed')
        if relevant and any(q.get('window') != relevant[0].get('window') for q in relevant):
            problems.append('native_target_changed_during_measurement')
    launch_ms = (first_live['wall_us'] - anchor) / 1000 if first_live and anchor else None
    if launch_ms is None or launch_ms < 0 or launch_ms > MAX_LAUNCH_MS:
        problems.append('cold_launch_exceeds_15_seconds_or_unknown')
    menu = next((r for r in rows if r.get('event') == 'menu_ready'), None)
    route = next((r for r in rows if r.get('event') == 'route'), None)
    performance = [r for r in rows if r.get('event') == 'perf']
    if not performance:
        problems.append('at_least_120_live_frames_after_warmup_required')
    previous_end = None
    for p in performance:
        if not validate_performance(p):
            problems.append('invalid_live_frame_aggregate')
            continue
        if not first_live or p['start_tick_us'] < first_live['tick_us'] or (previous_end is not None and p['start_tick_us'] < previous_end):
            problems.append('performance_window_overlap_or_before_gameplay')
        previous_end = p['end_tick_us']
        if any(not live(s) for s in states if p['start_tick_us'] <= s['tick_us'] <= p['end_tick_us']):
            problems.append('performance_window_contains_nonlive_state')
        if p['p95_ms'] > MAX_P95_MS:
            problems.append('live_frame_p95_exceeds_33_4_ms')
    return {'schema': 1, 'accepted': not problems, 'status': 'pass' if not problems else 'fail',
            'scope': 'One native iOS process, full-quality launch and observed live rendering cadence. External launch/freshness evidence required.',
            'input': {'bytes': len(raw), 'sha256': hashlib.sha256(raw).hexdigest()},
            'thresholds': {'process_to_live_max_ms': MAX_LAUNCH_MS, 'p95_max_ms': MAX_P95_MS, 'warmup_frames': WARMUP_FRAMES, 'minimum_frames': MIN_FRAMES},
            'reasons': sorted(set(problems)), 'error_line_numbers': error_lines,
            'process_to_live_ms': launch_ms,
            'menu_to_live_ms': (first_live['tick_us'] - menu['tick_us']) / 1000 if first_live and menu else None,
            'route_to_live_ms': (first_live['tick_us'] - route['tick_us']) / 1000 if first_live and route else None,
            'fresh_app_data_attested': bool(fresh_app_data), 'external_start_supplied': anchor is not None,
            'platform': 'simulator' if b.get('simulator') is True else 'physical_ios' if b.get('simulator') is False else 'unknown',
            'performance': [{k: p.get(k) for k in ('n', 'warmup', 'p50_ms', 'p95_ms', 'max_ms', 'sum_ms', 'quality_ok', 'live_only')} for p in performance],
            'raw_log_text_copied': False,
            'metric_limit': 'Wall-clock frame_post_draw intervals, not a hardware display-present or GPU-fence measurement.'}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('log', type=Path)
    parser.add_argument('--process-start-unix-us', type=int)
    parser.add_argument('--fresh-app-data', action='store_true', help='Attest externally verified fresh isolated app data; never inferred from observer')
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    report = analyze(args.log.read_bytes(), args.process_start_unix_us, args.fresh_app_data)
    data = json.dumps(report, indent=2, sort_keys=True) + '\n'
    if args.output:
        args.output.write_text(data)
    print(data, end='')
    raise SystemExit(0 if report['accepted'] else 1)
