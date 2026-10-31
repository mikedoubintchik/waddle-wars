#!/usr/bin/env python3
"""Install diagnostic observer only into an already isolated copied iOS candidate."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil


def guard_settings(raw):
    """Read only exact scalar isolation keys; Godot input dictionaries are not INI."""
    wanted = {('application', 'config/use_custom_user_dir'),
              ('application', 'config/custom_user_dir_name'),
              ('commerce', 'revenuecat_test_mode')}
    section = ''
    result = {}
    for line in raw.splitlines():
        heading = re.fullmatch(r'\s*\[([A-Za-z0-9_.-]+)\]\s*', line)
        if heading:
            section = heading[1]
            continue
        assignment = re.fullmatch(r'\s*([A-Za-z0-9_/.-]+)\s*=\s*(.*?)\s*', line)
        if assignment and (section, assignment[1]) in wanted:
            key = (section, assignment[1])
            if key in result:
                raise ValueError('Duplicate isolation setting')
            result[key] = assignment[2]
    return result


def install(candidate):
    here = Path(__file__).resolve().parent
    repo = here.parents[2]
    candidate = candidate.resolve()
    if candidate == repo or not (candidate / 'revenuecat-test-candidate.json').is_file():
        raise ValueError('Requires copied RevenueCat test candidate, never source project')
    project = candidate / 'project.godot'
    raw = project.read_text()
    cfg = guard_settings(raw)
    required = [('application', 'config/use_custom_user_dir', 'true'),
                ('application', 'config/custom_user_dir_name', '"waddle-wars-revenuecat-native-local"'),
                ('commerce', 'revenuecat_test_mode', 'true')]
    if any(cfg.get((section, key), '') != value for section, key, value in required):
        raise ValueError('Candidate isolation/test-mode guard failed')
    if 'NativeIOSPerformanceObserver=' in raw:
        raise ValueError('Observer already installed')
    source = here / 'native_performance_observer.gd'
    destination = candidate / 'tools/dev/ios_simulator_metal/native_performance_observer.gd'
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, destination)
    if '[autoload]' not in raw:
        raise ValueError('Candidate lacks autoload section')
    raw = re.sub(r'(\[autoload\]\n.*?)(?=\n\[|\Z)',
                 lambda m: m[1].rstrip() + '\nNativeIOSPerformanceObserver="*res://tools/dev/ios_simulator_metal/native_performance_observer.gd"\n',
                 raw, count=1, flags=re.S)
    if '[qa]' in raw:
        raw = raw.replace('[qa]', '[qa]\nnative_ios_performance_observer=true', 1)
    else:
        raw += '\n[qa]\nnative_ios_performance_observer=true\n'
    project.write_text(raw)
    return {'observer_sha256': hashlib.sha256(source.read_bytes()).hexdigest(),
            'quality_mutations': False, 'candidate_only': True}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('candidate', type=Path)
    print(json.dumps(install(parser.parse_args().candidate)))
