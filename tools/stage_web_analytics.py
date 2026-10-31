#!/usr/bin/env python3
"""Stage analytics and its public notices alongside an existing Web export."""
from pathlib import Path
import argparse
import re
import shutil

ROOT = Path(__file__).resolve().parents[1]
FILES = ('analytics.js', 'oauth-home.html', 'oauth-privacy.html', 'native/privacy.html', 'native/delete-data.html')

def stage(destination: Path, build: str) -> None:
    if not re.fullmatch(r'[a-zA-Z0-9._-]{1,64}', build):
        raise ValueError('Invalid analytics build identifier')
    for relative in FILES:
        target = destination / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / 'web' / relative, target)
    home = destination / 'oauth-home.html'
    home.write_text(home.read_text().replace("build: 'homepage-analytics-v1'", f"build: '{build}'"))
    entry = destination / 'index.html'
    if entry.is_file():
        entry.write_text(entry.read_text().replace("'web-unversioned'", repr(build), 1))

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--build', required=True)
    args = parser.parse_args()
    stage(args.output, args.build)
