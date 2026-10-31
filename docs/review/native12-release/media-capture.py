#!/usr/bin/env python3
"""Execute only inside serialized sealed media batch, after native builds.
Use already imported Android52 project; temporarily supply existing QA harnesses
and an isolated user directory. Restore exact prepared files in finally.
"""
from pathlib import Path
import hashlib
import json
import subprocess

D = Path('/Users/ninja/Fun/waddle-wars/docs/review/native12-release')
M = Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/native12-store-media')
S = Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/graphics12/source')
P = Path.home() / 'Library/Application Support/WaddleWarsLaunchCandidates/android-graphics12-production-b52/project'
HARNESS = ['tests/offscreen_frontend_shot.gd', 'tests/offscreen_frontend_shot.tscn',
           'tests/runner_shot.gd', 'tests/runner_shot.tscn']
USERDIR = 'WaddleWarsCapture52StoreMedia'


def main():
    if not (P / '.godot/global_script_class_cache.cfg').is_file():
        raise SystemExit('Android52 imported project required; no automatic import')
    M.mkdir(parents=True, exist_ok=True)
    names = HARNESS + ['override.cfg']
    before = {n: ((P / n).read_bytes() if (P / n).exists() else None) for n in names}
    harness = {n: (S / n).read_bytes() for n in HARNESS}
    # Returning-player presentation using the existing user setting, capture-only.
    runner = harness['tests/runner_shot.gd']
    marker = b'\tRunnerPlayer.autopilot = true\n'
    if runner.count(marker) != 1:
        raise SystemExit('Capture harness anchor changed; review required')
    harness['tests/runner_shot.gd'] = runner.replace(
        marker, b'\tSettingsManager.set_setting("gameplay", "tutorial_prompts", false)\n' + marker)
    tests_existed = (P / 'tests').exists()
    if before['override.cfg'] is not None:
        (M / 'capture-override-original.cfg').write_bytes(before['override.cfg'])
    receipt = {'source_sha256': '15c451276e3ad2975e3aab404dd5fbb3a1954da2c30d267a0403b8d2bad4d194',
               'project': str(P), 'capture': 'Actual Godot renderer; autopilot input; not physical-device evidence',
               'isolated_user_directory_name': USERDIR, 'outputs': []}
    try:
        (P / 'tests').mkdir(exist_ok=True)
        for name, data in harness.items():
            (P / name).write_bytes(data)
        for item in json.loads((D / 'media-plan.json').read_text())['minimal_replacement']:
            width, height = item['dimensions']
            dest = M / (item['name'] + '-gameplay_0.png')
            if dest.exists():
                raise SystemExit('Existing capture retained; reconcile before retry: ' + str(dest))
            (P / 'override.cfg').write_text(
                '[application]\nconfig/use_custom_user_dir=true\n'
                f'config/custom_user_dir_name="{USERDIR}"\n'
                '[display]\n'
                f'window/size/viewport_width={width}\nwindow/size/viewport_height={height}\n'
                f'window/size/window_width_override={width}\nwindow/size/window_height_override={height}\n')
            cmd = [str(x).replace('ABSOLUTE_NEW_CAPTURE_ROOT', str(M)).replace(str(S), str(P))
                   for x in item['recommended_capture_argv']]
            with (M / (item['name'] + '.log')).open('w') as log:
                subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=90)
            if not dest.is_file():
                raise SystemExit('Capture missing; no automatic retry')
            # PNG IHDR dimensions; do not resize or transform here.
            header = dest.read_bytes()[:24]
            actual = [int.from_bytes(header[16:20], 'big'), int.from_bytes(header[20:24], 'big')]
            if header[:8] != b'\x89PNG\r\n\x1a\n' or actual != [width, height]:
                raise SystemExit('Unexpected capture dimensions')
            receipt['outputs'].append({'file': str(dest), 'dimensions': actual,
                                       'sha256': hashlib.sha256(dest.read_bytes()).hexdigest()})
    finally:
        for name, data in before.items():
            if data is None:
                (P / name).unlink(missing_ok=True)
            else:
                (P / name).write_bytes(data)
        if not tests_existed and (P / 'tests').exists() and not any((P / 'tests').iterdir()):
            (P / 'tests').rmdir()
        for name, data in before.items():
            if ((P / name).read_bytes() if (P / name).exists() else None) != data:
                raise SystemExit('Prepared source restoration failed: ' + name)
    receipt['state'] = 'captured_dimensions_verified_visual_review_pending'
    (M / 'capture-receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps(receipt, indent=2))


if __name__ == '__main__':
    main()
