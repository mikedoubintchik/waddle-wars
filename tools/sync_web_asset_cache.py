#!/usr/bin/env python3
"""Embed public asset cache before Godot loader without an extra request."""
from pathlib import Path
import argparse
import re
ROOT = Path(__file__).resolve().parents[1]
START = '<!-- WADDLE_ASSET_CACHE_START -->'
END = '<!-- WADDLE_ASSET_CACHE_END -->'
def render(preset, javascript):
    block = (START + '\n<script>\n' + javascript + '\n</script>\n' + END + '\n')
    encoded = block.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n')
    existing = re.compile(re.escape(START) + r'.*?' + re.escape(END) + r'(?:\\n)?', re.S)
    if existing.search(preset):
        return existing.sub(lambda _: encoded, preset, count=1)
    return preset.replace('html/head_include="', 'html/head_include="' + encoded, 1)
if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    path = ROOT / 'export_presets.cfg'
    old = path.read_text(); new = render(old, (ROOT/'web/asset_cache.js').read_text())
    if args.check:
        if old != new: raise SystemExit('Asset cache include stale; run python3 tools/sync_web_asset_cache.py')
    else: path.write_text(new)
