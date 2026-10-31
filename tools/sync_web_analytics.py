#!/usr/bin/env python3
"""Embed canonical analytics bridge in Godot's head include; no extra export asset."""
from pathlib import Path
import argparse
import re

ROOT = Path(__file__).resolve().parents[1]
START = '<!-- WADDLE_ANALYTICS_START -->'
END = '<!-- WADDLE_ANALYTICS_END -->'

def render(preset: str, javascript: str) -> str:
    encoded = (START + '\n<script>\n' + javascript + '\n</script>\n' + END + '\n').replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n')
    existing = re.compile(re.escape(START) + r'.*?' + re.escape(END) + r'(?:\\n)?', re.S)
    if existing.search(preset):
        return existing.sub(lambda _: encoded, preset, count=1)
    return preset.replace('html/head_include="', 'html/head_include="' + encoded, 1)

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    path = ROOT / 'export_presets.cfg'
    old = path.read_text()
    new = render(old, (ROOT / 'web/analytics.js').read_text())
    if args.check:
        if old != new:
            raise SystemExit('Analytics head include stale; run python3 tools/sync_web_analytics.py')
    else:
        path.write_text(new)
