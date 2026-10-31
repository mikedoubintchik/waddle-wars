#!/usr/bin/env python3
"""Render bounded library derivatives inside an approved build_batch lease.

Run only through tools/storage/build_batch.py run with --out registered in
owned_outputs. Originals and accepted publication pointers are never changed.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools/storage'))
from build_batch import require_lease

FFMPEG = '/opt/homebrew/bin/ffmpeg'
FFPROBE = '/opt/homebrew/bin/ffprobe'
SOURCE = ROOT / 'qa_shots/marketing-pilot/next-clips/finished'
EXPECTED = {
    'This-route-cost-two-hearts.mp4': '962e4fe903d8a4c66afc3c08c4fcf485c9ef3ddc3eafe7a6901537f6f4e62a50',
}


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    out = args.out.resolve()
    require_lease(destination=out, platform='qa')
    src = SOURCE / 'This-route-cost-two-hearts.mp4'
    digest = hashlib.sha256(src.read_bytes()).hexdigest()
    if digest != EXPECTED[src.name]:
        raise RuntimeError('Source changed; inspect and approve a new edit recipe first')
    outputs = [out / f'{name}.mp4' for name in ('Two-hearts-tight', 'Harbour-lanes-clean', 'Obstacle-cost-clean')]
    if any(path.exists() for path in outputs):
        raise RuntimeError('Existing outputs require inspection; refusing silent overwrite')
    out.mkdir(parents=True, exist_ok=True)
    recipes = [
        ('Two-hearts-tight', 8.0, 18.4, 'Shorter opening and 0.77s retained end card; both real heart losses preserved.'),
        ('Harbour-lanes-clean', 3.0, 9.5, 'Caption-free native MP4 companion to M22 scene; not new footage.'),
        ('Obstacle-cost-clean', 10.0, 17.5, 'Native MP4 companion to M18 scene; no end card; not new footage.'),
    ]
    records = []
    for name, start, end, note in recipes:
        target = out / f'{name}.mp4'
        command = [FFMPEG, '-hide_banner', '-loglevel', 'error', '-n', '-i', str(src),
                   '-vf', f'trim=start={start}:end={end},setpts=PTS-STARTPTS',
                   '-an', '-c:v', 'libx264', '-crf', '18', '-pix_fmt', 'yuv420p',
                   '-movflags', '+faststart', str(target)]
        run(*command)
        run(FFMPEG, '-v', 'error', '-i', str(target), '-f', 'null', '-')
        probe = json.loads(run(FFPROBE, '-v', 'error', '-show_entries',
                              'format=duration,size:stream=codec_name,width,height,nb_frames',
                              '-of', 'json', str(target)))
        run(FFMPEG, '-hide_banner', '-loglevel', 'error', '-n', '-i', str(target),
            '-vf', 'fps=2,scale=180:320,tile=6x4', '-frames:v', '1', str(out / f'{name}-review.jpg'))
        records.append({'name': name, 'path': str(target), 'sha256': hashlib.sha256(target.read_bytes()).hexdigest(),
                        'source': str(src), 'source_sha256': digest, 'source_interval_seconds': [start, end],
                        'source_build': 'web-20261024-55941c393525', 'note': note, 'command': command,
                        'probe': probe, 'decode': 'pass', 'visual_acceptance': 'pending',
                        'audio': 'silent', 'fresh_footage': False})
    (out / 'render-receipt.json').write_text(json.dumps(records, indent=2) + '\n')
    print(json.dumps({'rendered': len(records), 'visual_acceptance': 'pending', 'receipt': str(out / 'render-receipt.json')}))


if __name__ == '__main__':
    main()
