#!/usr/bin/env python3
"""Capture one actual Godot preview from the already imported frozen source.

Run ONLY inside coordinator-owned sealed build_batch AFTER native builds. The
already imported frozen source is used without another import or copy. Exact
override.cfg bytes are restored in finally; gameplay source is never changed.
Based on store-media-20261024/capture-recipe.json: 886x1920, 30fps, 16s trim.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import time

ROOT = Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/native12-store-media')
SOURCE = Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/graphics12/source')
NATIVE = Path.home() / 'Library/Application Support/WaddleWarsLaunchCandidates/android-graphics12-production-b52/project'
GODOT = '/Applications/Godot.app/Contents/MacOS/Godot'
FFMPEG = '/opt/homebrew/bin/ffmpeg'
FFPROBE = '/opt/homebrew/bin/ffprobe'
SOURCE_ID = '15c451276e3ad2975e3aab404dd5fbb3a1954da2c30d267a0403b8d2bad4d194'


def run(argv, log, timeout):
    with log.open('wb') as stream:
        subprocess.run(argv, stdout=stream, stderr=subprocess.STDOUT, check=True, timeout=timeout)


def probe(path):
    return json.loads(subprocess.check_output([FFPROBE, '-v', 'error', '-show_streams',
                        '-show_format', '-of', 'json', str(path)], timeout=30))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--project', type=Path, required=True)
    parser.add_argument('--source-sha256', required=True)
    args = parser.parse_args()
    project = args.project.resolve()
    if args.source_sha256 != SOURCE_ID:
        raise SystemExit('Frozen source identity mismatch')
    if project not in (SOURCE.resolve(), NATIVE.resolve()):
        raise SystemExit('Use exact frozen source or imported Android52 project after native builds')
    for needed in ['project.godot', '.godot/global_script_class_cache.cfg']:
        if not (project / needed).is_file():
            raise SystemExit('Prepared imported capture project required: ' + needed)
    override = project / 'override.cfg'
    original_override = override.read_bytes() if override.exists() else None
    output = ROOT / 'preview52'
    output.mkdir(exist_ok=False, parents=True)
    if original_override is not None:
        (output / 'override-original.cfg').write_bytes(original_override)
    raw = output / 'portrait-gameplay-source.avi'
    target = output / 'waddle-wars-app-preview52.mp4'
    capture = [GODOT, '--path', str(project), '--fixed-fps', '30', '--write-movie', str(raw),
               'res://tests/runner_shot.tscn', '--', 'phone_preview=1', 'w=886', 'h=1920',
               'at=33', 'out=' + str(output / 'poster.png')]
    harness_paths = ['tests/runner_shot.gd', 'tests/runner_shot.tscn']
    harness_before = {n: ((project / n).read_bytes() if (project / n).exists() else None) for n in harness_paths}
    source_harness = {n: (SOURCE / n).read_bytes() for n in harness_paths}
    # Returning-player presentation using the existing user setting, capture-only.
    runner = source_harness['tests/runner_shot.gd']
    marker = b'\tRunnerPlayer.autopilot = true\n'
    if runner.count(marker) != 1:
        raise SystemExit('Capture harness anchor changed; review required')
    source_harness['tests/runner_shot.gd'] = runner.replace(
        marker, b'\tSettingsManager.set_setting("gameplay", "tutorial_prompts", false)\n' + marker)
    tests_existed = (project / 'tests').exists()
    started = time.monotonic()
    # A capture-only override is temporarily substituted; exact prior bytes retained.
    override.write_text('[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="WaddleWarsCapture52Preview"\n[display]\nwindow/size/viewport_width=886\nwindow/size/viewport_height=1920\n'
                        'window/size/window_width_override=886\nwindow/size/window_height_override=1920\n')
    try:
        (project / 'tests').mkdir(exist_ok=True)
        for name, content in source_harness.items():
            (project / name).write_bytes(content)
        run(capture, output / 'capture.log', 600)
    finally:
        for name, content in harness_before.items():
            if content is None:
                (project / name).unlink(missing_ok=True)
            else:
                (project / name).write_bytes(content)
        if not tests_existed and not any((project / 'tests').iterdir()):
            (project / 'tests').rmdir()
        if original_override is None:
            override.unlink()
        else:
            override.write_bytes(original_override)
        for name, content in harness_before.items():
            if ((project / name).read_bytes() if (project / name).exists() else None) != content:
                raise SystemExit('Capture harness restoration failed: ' + name)
        if (override.read_bytes() if override.exists() else None) != original_override:
            raise SystemExit('Capture override restoration failed')
    original = probe(raw)
    video = next(s for s in original['streams'] if s['codec_type'] == 'video')
    if (video['width'], video['height']) != (886, 1920) or float(original['format']['duration']) < 31:
        raise SystemExit('Capture dimensions/duration invalid; retained for diagnosis, no automatic retry')
    encoding = [FFMPEG, '-nostdin', '-n', '-ss', '15', '-i', str(raw), '-t', '16',
                '-vf', 'setsar=1', '-c:v', 'libx264', '-profile:v', 'high', '-level', '4.0',
                '-pix_fmt', 'yuv420p', '-crf', '19', '-r', '30', '-c:a', 'aac', '-b:a', '192k',
                '-ar', '48000', '-ac', '2', '-movflags', '+faststart', str(target)]
    run(encoding, output / 'encode.log', 180)
    info = probe(target)
    v = next(s for s in info['streams'] if s['codec_type'] == 'video')
    a = next(s for s in info['streams'] if s['codec_type'] == 'audio')
    if ((v['width'], v['height'], v['codec_name'], v['pix_fmt'], v['r_frame_rate']) !=
        (886, 1920, 'h264', 'yuv420p', '30/1') or a['codec_name'] != 'aac' or
        int(a['sample_rate']) != 48000 or a['channels'] != 2 or
        not 15.9 <= float(info['format']['duration']) <= 16.2):
        raise SystemExit('Encoded preview format gate failed')
    run([FFMPEG, '-nostdin', '-v', 'error', '-i', str(target), '-f', 'null', '-'],
        output / 'decode.log', 90)
    receipt = {'state': 'encoded_format_and_decode_verified_visual_review_pending',
               'source_sha256': SOURCE_ID, 'project': str(project), 'file': str(target),
               'sha256': hashlib.sha256(target.read_bytes()).hexdigest(),
               'bytes': target.stat().st_size, 'dimensions': [886, 1920], 'duration': 16,
               'fps': 30, 'capture': 'Actual Godot renderer; autopilot input; not physical-device footage',
               'capture_argv': capture, 'encoding_argv': encoding,
               'elapsed_seconds': round(time.monotonic() - started, 1),
               'raw_original': str(raw), 'visual_review': 'Coordinator must review before upload'}
    (output / 'receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps(receipt, indent=2))


if __name__ == '__main__':
    main()
