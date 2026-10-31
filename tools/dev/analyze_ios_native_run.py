#!/usr/bin/env python3
"""Analyze a single PID's native iOS gameplay traces without exposing raw log text.

This validates observed startup/gameplay only. Cache freshness, exact app binary,
visual correctness and physical-device performance require separate evidence.
"""
from __future__ import annotations
import argparse
from datetime import datetime
import hashlib
import json
import math
from pathlib import Path
import re

RUNNER = 'res://scenes/gameplay/runner.tscn'
PID = re.compile(r'\b[\w.-]+\[(\d+):[^\]]+\]')
STAMP = re.compile(r'^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d(?:\.\d+)?')
ERROR = re.compile(r'\b(?:SCRIPT ERROR|USER ERROR|ERROR|FATAL):|\[(?:ERROR|FATAL)\]', re.I)
BASELINE_MOUSE_DIAGNOSTIC = ('servers/display/display_server.cpp:536:mouse_get_position(): '
    'Mouse is not supported by this display server. Method/function failed. Returning: Point2i()')
MARKERS = ('[native_run_trace]', '[runner_load_qa]', '[router_load_qa]', '[simulator_raster]')


def number(value):
    return type(value) in (int, float) and math.isfinite(value)


def safe_point(row):
    numeric = ('tick_ms', 'frame', 'distance', 'scale_3d')
    flags = ('build_finished', 'running', 'busy', 'presenting', 'recovery', 'ios')
    return {key: value for key, value in row.items()
            if (key in numeric and number(value)) or (key in flags and type(value) is bool)}


def parse_json(payload):
    value = json.loads(payload, parse_constant=lambda _: None)
    if not isinstance(value, dict):
        raise ValueError('Expected object')
    return value


def analyze(logs, pid, max_gap_ms=10000, allow_baseline_mouse_diagnostic=False):
    """logs is [(safe_name, bytes)]. Explicit PID required; unprefixed lines never attributed."""
    if type(pid) is not int or pid <= 0 or max_gap_ms <= 0:
        raise ValueError('Positive PID and gap required')
    evidence, events, seen = [], [], set()
    unassigned = 0
    for name, raw in logs:
        evidence.append({'name': Path(name).name, 'sha256': hashlib.sha256(raw).hexdigest(), 'bytes': len(raw)})
        for line_number, line in enumerate(raw.decode('utf-8', errors='replace').splitlines(), 1):
            match = PID.search(line)
            if not match:
                unassigned += int(any(mark in line for mark in MARKERS))
                continue
            if int(match[1]) != pid or line in seen:
                continue
            seen.add(line)
            stamp = STAMP.match(line)
            events.append((stamp[0] if stamp else '', len(events), Path(name).name, line_number, line))
    events.sort(key=lambda x: (x[0], x[1]))
    points, stages, routes, profiles, errors, recoveries, malformed = [], [], [], [], [], [], []
    known_diagnostics = []
    for timestamp, _, name, line_number, line in events:
        location = {'source': name, 'line': line_number, 'timestamp': timestamp or None}
        # No provider error text or arbitrary JSON/string fields enter the report.
        if ERROR.search(line) or (re.search(r'\s(?:E|F)\s+[^\s]+\[\d+:', line) and not re.search(r'\bWARN(?:ING)?:', line, re.I)):
            errors.append(location)
            if allow_baseline_mouse_diagnostic and re.search(r'\[[^\]]*:ERROR\] ' + re.escape(BASELINE_MOUSE_DIAGNOSTIC) + r'$', line):
                known_diagnostics.append({**location, 'diagnostic': 'reviewed_stock_ios_mouse_unsupported'})
        try:
            if '[native_run_trace]' in line:
                original = parse_json(line.split('[native_run_trace]', 1)[1].strip())
                required = ('tick_ms', 'frame', 'busy', 'presenting', 'recovery', 'ios')
                if any(key not in original for key in required):
                    raise ValueError('Missing trace fields')
                if not all(number(original[key]) and original[key] >= 0 for key in ('tick_ms', 'frame')):
                    raise ValueError('Invalid tick/frame')
                if not all(type(original[key]) is bool for key in ('busy', 'presenting', 'recovery', 'ios')):
                    raise ValueError('Invalid flags')
                scene = original.get('scene')
                row = {**location, **safe_point(original), 'runner_scene': scene == RUNNER,
                       'pre_runner_scene': isinstance(scene, str) and scene != RUNNER}
                row['renderer'] = original.get('renderer') if original.get('renderer') in ('gl_compatibility', 'mobile', 'gl_compatibility_es', 'forward_plus') else None
                if row['runner_scene'] and (any(type(original.get(k)) is not bool for k in ('running', 'build_finished')) or not number(original.get('distance'))):
                    raise ValueError('Invalid/missing Runner fields')
                points.append(row)
                if original['recovery']:
                    recoveries.append(location)
                if original.get('autoroute') == 'Game.start_runner':
                    routes.append({**location, 'tick_ms': original['tick_ms'], 'basis': 'autoroute'})
                pressed = original.get('pressed', [])
                if isinstance(pressed, list) and any(isinstance(x, str) and re.search(r'\bWADDLE\s+RUN\b', x, re.I) for x in pressed):
                    routes.append({**location, 'tick_ms': original['tick_ms'], 'basis': 'pressed_waddle_run_observed',
                                   'timing_limit': 'First trace after actual button signal; not exact dispatch timestamp.'})
            elif '[runner_load_qa]' in line:
                payload = line.split('[runner_load_qa]', 1)[1]
                match = re.search(r'\bstage=([a-z_]+)\s+elapsed_ms=(\d+)\s+frame=(\d+)', payload)
                if match:
                    stages.append({**location, 'stage': match[1], 'elapsed_ms': int(match[2]), 'frame': int(match[3])})
            elif '[router_load_qa]' in line:
                payload = line.split('[router_load_qa]', 1)[1]
                if re.search(r'\bstage=recovery', payload):
                    recoveries.append(location)
                match = re.search(r'\bstage=(\w+)\s+scene=(\S+)\s+tick_ms=(\d+)\s+frame=(\d+)', payload)
                if match and match[2] in (RUNNER, 'runner.tscn') and match[1] == 'deadline_started':
                    routes.append({**location, 'tick_ms': int(match[3]), 'basis': 'router_deadline_started'})
            elif '[simulator_raster]' in line:
                payload = line.split('[simulator_raster]', 1)[1].strip()
                if payload.startswith('activated '):
                    original = parse_json(payload[len('activated '):])
                    row = {**location, 'kind': 'activated'}
                    if original.get('profile') == 'ios-simulator-software-raster':
                        row['profile'] = original['profile']
                    if number(original.get('scale')):
                        row['scale'] = original['scale']
                    for key in ('backing_size', 'target_size'):
                        value = original.get(key)
                        if isinstance(value, list) and len(value) == 2 and all(number(x) and x > 0 for x in value):
                            row[key] = value
                    settings = original.get('settings', {})
                    row['settings'] = {key: settings[key] for key in ('display/shadow_quality', 'display/msaa') if settings.get(key) in ('off', 'low', 'medium', 'high', '2x', '4x', '8x')}
                    profiles.append(row)
                elif payload.startswith('explicit_debug_profile'):
                    match = re.search(r'\bscale=([\d.]+)', payload)
                    profiles.append({**location, 'kind': 'requested_only', 'scale': float(match[1]) if match else None})
        except (ValueError, TypeError, KeyError, AttributeError):
            malformed.append(location)
    point_conflicts, clock_reset, gaps = [], False, []
    by_tick = {}
    unique = []
    for row in points:
        tick = row['tick_ms']
        signature = {k: v for k, v in row.items() if k not in ('source', 'line', 'timestamp')}
        if tick in by_tick:
            if signature != by_tick[tick]:
                point_conflicts.append({'tick_ms': tick})
            continue
        by_tick[tick] = signature
        if unique and (tick < unique[-1]['tick_ms'] or row['frame'] < unique[-1]['frame']):
            clock_reset = True
        unique.append(row)
    points = unique
    candidate, movement = [], None
    for row in points:
        eligible = (row['runner_scene'] and row.get('ios') is True and row.get('build_finished') is True
                    and row.get('running') is True and all(row.get(k) is False for k in ('busy', 'presenting', 'recovery'))
                    and number(row.get('distance')) and row['distance'] > 0)
        if not eligible:
            candidate = []
            continue
        if candidate:
            previous = candidate[-1]
            delta = row['tick_ms'] - previous['tick_ms']
            if delta > max_gap_ms:
                gaps.append({'from_tick_ms': previous['tick_ms'], 'to_tick_ms': row['tick_ms'], 'gap_ms': delta})
            if delta <= 0 or delta > max_gap_ms or row['frame'] <= previous['frame'] or row['distance'] <= previous['distance']:
                candidate = []
        candidate.append(row)
        if len(candidate) >= 3 and movement is None:
            movement = candidate[:3]
    # Multiple markers can describe one route. Prefer direct autoroute/deadline,
    # then actual button-signal observation, then the real Runner setup boundary.
    route_choices = ([x for x in routes if x['basis'] == 'autoroute']
                     or [x for x in routes if x['basis'] == 'router_deadline_started']
                     or [x for x in routes if x['basis'] == 'pressed_waddle_run_observed'])
    if not route_choices and points and points[0]['timestamp']:
        anchor = points[0]
        for stage in stages:
            if stage['stage'] == 'ready_start' and stage['elapsed_ms'] == 0 and stage['timestamp']:
                elapsed = (datetime.fromisoformat(stage['timestamp']) - datetime.fromisoformat(anchor['timestamp'])).total_seconds() * 1000
                route_choices.append({**{k: stage[k] for k in ('source', 'line', 'timestamp')},
                    'tick_ms': round(anchor['tick_ms'] + elapsed),
                    'basis': 'runner_ready_start_clock_estimate',
                    'timing_limit': 'Actual Runner _ready start aligned through unified-log wallclock; excludes preceding route/resource load and is not exact dispatch time.'})
    route_ticks = sorted({x['tick_ms'] for x in route_choices})
    route = route_choices[0] if route_choices else None
    first = points[0] if points else None
    ready = next((x for x in points if x['runner_scene'] and x.get('build_finished') is True
                  and x.get('running') is True and all(x.get(k) is False for k in ('busy', 'presenting', 'recovery'))), None)
    reasons = []
    if recoveries: reasons.append('recovery_observed')
    blocking_error_count = len(errors) - len(known_diagnostics)
    if blocking_error_count: reasons.append('error_observed')
    if clock_reset: reasons.append('clock_or_frame_reset_same_pid')
    if point_conflicts: reasons.append('conflicting_same_tick_observations')
    if len(route_ticks) > 1: reasons.append('multiple_runner_routes_in_selected_pid')
    if malformed: reasons.append('malformed_or_incomplete_trace')
    if not points: reasons.append('no_attributed_observations')
    if not movement: reasons.append('three_consecutive_positive_increasing_distance_observations_missing')
    if not route: reasons.append('runner_route_start_missing')
    if route and movement and movement[0]['tick_ms'] < route['tick_ms']:
        reasons.append('movement_precedes_runner_route')
    if not first or not first['pre_runner_scene'] or (route and first['tick_ms'] > route['tick_ms']):
        reasons.append('pre_route_start_observation_missing')
    status = ('passed_with_known_diagnostic' if known_diagnostics else 'passed') if not reasons else ('failed' if recoveries or blocking_error_count or clock_reset or point_conflicts else 'incomplete')
    result = {'schema': 1, 'status': status, 'accepted': not reasons, 'pid': pid,
              'scope': 'Observed native iOS single-process startup and movement only; not cache freshness, visual fit or performance certification.',
              'inputs': evidence, 'max_observation_gap_ms': max_gap_ms, 'reasons': reasons,
              'trace_observations': len(points), 'unattributed_marker_lines_ignored': unassigned,
              'errors': errors, 'error_count': len(errors), 'blocking_error_count': blocking_error_count,
              'log_clean': not errors, 'known_diagnostics': known_diagnostics,
              'known_diagnostic_policy': {'explicit_opt_in': allow_baseline_mouse_diagnostic,
                  'exact_allowed_message': BASELINE_MOUSE_DIAGNOSTIC if allow_baseline_mouse_diagnostic else None,
                  'basis': 'Caller must independently review this exact diagnostic against a stock baseline; it remains counted and is never a zero-error claim.'},
              'recoveries': recoveries, 'malformed': malformed,
              'first_observed': first, 'runner_route_start': route, 'first_running_ready': ready,
              'first_build_finished': next((x for x in points if x['runner_scene'] and x.get('build_finished') is True), None),
              'first_uncovered': next((x for x in points if x['runner_scene'] and all(x.get(k) is False for k in ('busy', 'presenting', 'recovery'))), None),
              'movement_criterion_passed': movement is not None,
              'movement_evidence': movement or [], 'movement_gaps': gaps, 'runner_stages': stages,
              'profile_evidence': profiles, 'profile_activation_observed': any(x['kind'] == 'activated' for x in profiles),
              'observed_renderers': sorted({x['renderer'] for x in points if x['renderer']}),
              'observed_scale_3d': sorted({x['scale_3d'] for x in points if number(x.get('scale_3d'))}),
              'source_log_text_copied': False}
    if route and ready:
        result['route_to_first_running_ready_ms'] = ready['tick_ms'] - route['tick_ms']
    if route and movement:
        result['route_to_movement_verified_ms'] = movement[-1]['tick_ms'] - route['tick_ms']
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--log', type=Path, action='append', required=True)
    parser.add_argument('--pid', type=int, required=True)
    parser.add_argument('--max-gap-ms', type=int, default=10000)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--allow-baseline-mouse-diagnostic', action='store_true',
                        help='Explicitly reviewed exact stock iOS unsupported-mouse diagnostic only; remains reported, never log-clean.')
    args = parser.parse_args()
    result = analyze([(p.name, p.read_bytes()) for p in args.log], args.pid, args.max_gap_ms, args.allow_baseline_mouse_diagnostic)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open('x') as out:
        json.dump(result, out, indent=2, allow_nan=False)
        out.write('\n')
    print(json.dumps({'status': result['status'], 'accepted': result['accepted'], 'observations': result['trace_observations'], 'reasons': result['reasons']}))
    raise SystemExit(0 if result['accepted'] else 1)


if __name__ == '__main__':
    main()
