#!/usr/bin/env python3
"""Build a self-contained itch.io HTML5 ZIP and Poki/CrazyGames compliance audit from a Waddle Wars web export."""

import argparse
from datetime import datetime, timezone
import gzip
import hashlib
import json
from pathlib import Path
import re
import struct
import zipfile

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_SOURCE = ROOT / 'build/web-release122-20261208/build'
DEFAULT_OUT = ROOT / 'docs/review/portal-launch-20261216'

EXCLUDED_EXACT = {
    'analytics.js',
    'oauth-home.html',
    'oauth-privacy.html',
}

CORE_INITIAL_FILES = {
    'index.html',
    'index.js',
    'index.wasm',
    'index.pck',
    'index.audio.worklet.js',
    'index.audio.position.worklet.js',
    'loader-basecamp-v3.webp',
    'loader-card-v3.webp',
    'loader-courier-v3.webp',
    'loader-logo-v3.webp',
    'loader-track-v3.webp',
    'index.png',
}


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def should_include_in_itch_zip(rel_posix: str) -> bool:
    if rel_posix in EXCLUDED_EXACT:
        return False
    if rel_posix.startswith('native/'):
        return False
    if re.fullmatch(r'body_[a-z0-9_]+\.webp', rel_posix):
        # Lazy wardrobe outfit variants are fetched by origin + /releases/<build>/...;
        # itch.io hosts under /html/<id>/ so only the 8 local bare outfits inside index.pck apply.
        return False
    return True


def rewrite_portal_index(html: str) -> str:
    # 1. Remove pinned R2 <base href="/releases/.../"> so all assets resolve relative to ZIP root.
    out = re.sub(r'<base\s+href=["\'][^"\']*["\']\s*/?>\s*\n?', '', html, count=1, flags=re.IGNORECASE)

    # 2. Single-threaded export does not use SharedArrayBuffer; avoid failing non-COOP/COEP embeds.
    out, iso_count = re.subn(
        r'"ensureCrossOriginIsolationHeaders"\s*:\s*true',
        '"ensureCrossOriginIsolationHeaders":false',
        out,
    )
    if iso_count == 0 and '"ensureCrossOriginIsolationHeaders":false' not in out:
        raise ValueError('Could not locate ensureCrossOriginIsolationHeaders in GODOT_CONFIG')

    # 3. Replace WaddleAnalytics inline block with safe no-op stub (no cross-origin telemetry from portal).
    analytics_stub = (
        '<!-- WADDLE_ANALYTICS_START -->\n'
        '<script>\n'
        'window.WaddleAnalytics = Object.freeze({\n'
        '  track: function () { return false; },\n'
        '  setConsent: function () { return false; },\n'
        '  loaderFailure: function () {},\n'
        '  loaderStage: function () { return false; },\n'
        '  markAppOpen: function () { return false; },\n'
        '  onConsentChange: function () {},\n'
        '  isQA: function () { return true; },\n'
        '  setBuild: function () {},\n'
        '  getContext: function () { return { consent: "off" }; }\n'
        '});\n'
        '</script>\n'
        '<!-- WADDLE_ANALYTICS_END -->'
    )
    out, analytics_count = re.subn(
        r'<!-- WADDLE_ANALYTICS_START -->.*?<!-- WADDLE_ANALYTICS_END -->',
        analytics_stub,
        out,
        count=1,
        flags=re.DOTALL,
    )
    if analytics_count != 1:
        raise ValueError('Could not replace WADDLE_ANALYTICS block cleanly')

    # 4. Replace Clerk remote loader block with safe signed-out stub so portal builds never load remote Clerk scripts.
    clerk_stub = (
        '<script>\n'
        'window.__ww_auth = {\n'
        '  ready: true, signedIn: false, name: "", token: "", loading: false,\n'
        '  error: "", identityEpoch: 0, version: 1,\n'
        '  signIn: function () { this.error = "unavailable"; this.version += 1; },\n'
        '  signOut: function () {}\n'
        '};\n'
        '</script>'
    )
    out, clerk_count = re.subn(
        r'<script>\s*// Optional Clerk auth for the global leaderboard\..*?</script>',
        clerk_stub,
        out,
        count=1,
        flags=re.DOTALL,
    )
    if clerk_count != 1:
        raise ValueError('Could not replace Clerk auth block cleanly')

    # 5. Repoint og:image/share reference to local relative asset.
    out = out.replace("https://play.waddlewars.io/share.png", "share.png")

    for forbidden in (
        '<base ',
        'clerk.browser.js',
        'clerk.waddlewars.io',
        'pk_live_',
        'stunning-hen-13',
        '"ensureCrossOriginIsolationHeaders":true',
    ):
        if forbidden in out:
            raise ValueError(f'Portal index.html still contains forbidden token: {forbidden}')
    return out


def parse_godot_pck_breakdown(pck_path: Path) -> dict:
    """Inspect Godot 4 PCK entry table (read-only) to break down sizes by asset category."""
    categories = {}
    top_entries = []
    with pck_path.open('rb') as f:
        magic = f.read(4)
        if magic != b'GDPC':
            return {'error': f'Unexpected PCK magic: {magic!r}'}
        format_ver, ver_major, ver_minor, ver_patch = struct.unpack('<IIII', f.read(16))
        flags, file_base = struct.unpack('<IQ', f.read(12))
        if format_ver >= 3:
            dir_base = struct.unpack('<Q', f.read(8))[0]
            f.read(14 * 4)
            if dir_base:
                f.seek(dir_base)
        else:
            f.read(16 * 4)
        file_count = struct.unpack('<I', f.read(4))[0]
        for _ in range(file_count):
            path_len = struct.unpack('<I', f.read(4))[0]
            raw_path = f.read(path_len).rstrip(b'\x00').decode('utf-8', errors='replace')
            offset, size = struct.unpack('<QQ', f.read(16))
            _md5 = f.read(16)
            _entry_flags = struct.unpack('<I', f.read(4))[0]
            suffix = Path(raw_path).suffix.lower() or '<none>'
            bucket = categories.setdefault(suffix, {'count': 0, 'bytes': 0})
            bucket['count'] += 1
            bucket['bytes'] += size
            top_entries.append((size, raw_path))
    top_entries.sort(reverse=True)
    return {
        'format_version': format_ver,
        'godot_version': f'{ver_major}.{ver_minor}.{ver_patch}',
        'file_count': file_count,
        'by_extension': [
            {'ext': ext, 'count': info['count'], 'bytes': info['bytes'], 'mib': round(info['bytes'] / 1048576, 2)}
            for ext, info in sorted(categories.items(), key=lambda kv: -kv[1]['bytes'])
        ],
        'largest_files': [
            {'path': path, 'bytes': size, 'mib': round(size / 1048576, 2)}
            for size, path in top_entries[:15]
        ],
    }


def package_portal_zip(source_dir: Path, out_dir: Path, zip_name: str = 'waddle-wars-itch-html5.zip') -> dict:
    if not source_dir.is_dir():
        raise FileNotFoundError(f'Source build dir not found: {source_dir}')
    out_dir.mkdir(parents=True, exist_ok=True)
    zip_path = out_dir / zip_name

    index_src = source_dir / 'index.html'
    build_match = re.search(r'<meta\s+name="waddle-build"\s+content="([^"]+)"', index_src.read_text(encoding='utf-8'))
    build_id = build_match.group(1) if build_match else 'unknown'

    rewritten_index = rewrite_portal_index(index_src.read_text(encoding='utf-8')).encode('utf-8')
    included_rows = []
    excluded_counts = {'body_webp': 0, 'native_or_site': 0}

    with zipfile.ZipFile(zip_path, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for file_path in sorted(p for p in source_dir.rglob('*') if p.is_file()):
            rel = file_path.relative_to(source_dir).as_posix()
            if not should_include_in_itch_zip(rel):
                if rel.startswith('body_'):
                    excluded_counts['body_webp'] += 1
                else:
                    excluded_counts['native_or_site'] += 1
                continue
            payload = rewritten_index if rel == 'index.html' else file_path.read_bytes()
            zf.writestr(rel, payload)
            gz_bytes = len(gzip.compress(payload, compresslevel=6)) if rel in CORE_INITIAL_FILES or rel.endswith(('.wasm', '.pck', '.js', '.html')) else len(payload)
            included_rows.append({
                'path': rel,
                'raw_bytes': len(payload),
                'gzip6_bytes': gz_bytes,
                'sha256': sha256_bytes(payload),
            })

    with zipfile.ZipFile(zip_path, 'r') as zf:
        bad = zf.testzip()
        if bad is not None:
            raise RuntimeError(f'Corrupt ZIP member: {bad}')
        zip_entries = zf.infolist()
        compressed_sum = sum(info.compress_size for info in zip_entries)

    total_raw = sum(r['raw_bytes'] for r in included_rows)
    max_single = max(included_rows, key=lambda r: r['raw_bytes'])
    max_path_len = max(len(r['path']) for r in included_rows)
    wasm_row = next(r for r in included_rows if r['path'] == 'index.wasm')
    pck_row = next(r for r in included_rows if r['path'] == 'index.pck')
    js_row = next(r for r in included_rows if r['path'] == 'index.js')
    initial_gzip_bytes = sum(r['gzip6_bytes'] for r in included_rows if r['path'] in CORE_INITIAL_FILES)

    pck_breakdown = parse_godot_pck_breakdown(source_dir / 'index.pck')

    mib = 1048576
    mb = 1_000_000
    limits = {
        'itch_io': {
            'max_files': 1000,
            'actual_files': len(included_rows),
            'max_single_file_mib': 200,
            'actual_max_single_file_mib': round(max_single['raw_bytes'] / mib, 2),
            'max_extracted_mib': 500,
            'actual_extracted_mib': round(total_raw / mib, 2),
            'max_path_chars': 240,
            'actual_max_path_chars': max_path_len,
            'zip_bytes': zip_path.stat().st_size,
            'zip_mib': round(zip_path.stat().st_size / mib, 2),
            'shared_array_buffer_required': False,
            'compliant': (
                len(included_rows) <= 1000
                and max_single['raw_bytes'] <= 200 * mib
                and total_raw <= 500 * mib
                and max_path_len <= 240
            ),
        },
        'crazygames': {
            'initial_download_limit_mb': 50.0,
            'mobile_feature_target_mb': 20.0,
            'total_size_limit_with_sdk_mb': 250.0,
            'total_size_limit_basic_mb': 50.0,
            'max_files': 1500,
            'actual_initial_gzip_mb': round(initial_gzip_bytes / mb, 2),
            'actual_wasm_gzip_mb': round(wasm_row['gzip6_bytes'] / mb, 2),
            'actual_pck_gzip_mb': round(pck_row['gzip6_bytes'] / mb, 2),
            'delta_over_50mb_initial_mb': round((initial_gzip_bytes / mb) - 50.0, 2),
            'delta_over_20mb_mobile_mb': round((initial_gzip_bytes / mb) - 20.0, 2),
            'sdk_integrated': False,
            'sdk_requirements': [
                'CrazyGames SDK v3 script + CrazyGames.SDK.game.loadingStart()/loadingStop()',
                'gameplayStart() / gameplayStop() around active Waddle Run & menus',
                'happytime() on new best / Daily Trail clear; ad breaks where applicable',
                'Remove external App Store / Google Play / waddlewars.io outbound fallback links',
            ],
            'compliant_for_launch': False,
        },
        'poki': {
            'recommended_initial_download_mb': 5.0,
            'recommended_total_size_mb': 8.0,
            'actual_initial_gzip_mb': round(initial_gzip_bytes / mb, 2),
            'actual_wasm_gzip_mb': round(wasm_row['gzip6_bytes'] / mb, 2),
            'actual_pck_gzip_mb': round(pck_row['gzip6_bytes'] / mb, 2),
            'delta_over_5mb_target_mb': round((initial_gzip_bytes / mb) - 5.0, 2),
            'sdk_integrated': False,
            'sdk_requirements': [
                'PokiSDK script in <head> + PokiSDK.init() at startup',
                'PokiSDK.gameLoadingFinished() once menu renders',
                'PokiSDK.gameplayStart() / gameplayStop() + commercialBreak() on retry',
                'No external store/social links or third-party account modals inside Poki frame',
            ],
            'compliant_for_launch': False,
        },
    }

    receipt = {
        'generated_utc': datetime.now(timezone.utc).isoformat(),
        'source_dir': str(source_dir),
        'build_id': build_id,
        'zip_path': str(zip_path),
        'zip_sha256': sha256_bytes(zip_path.read_bytes()),
        'zip_compressed_payload_bytes': compressed_sum,
        'excluded_counts': excluded_counts,
        'sizes': {
            'total_raw_bytes': total_raw,
            'total_raw_mib': round(total_raw / mib, 2),
            'initial_gzip6_bytes': initial_gzip_bytes,
            'initial_gzip6_mb': round(initial_gzip_bytes / mb, 2),
            'wasm_raw_bytes': wasm_row['raw_bytes'],
            'wasm_gzip6_bytes': wasm_row['gzip6_bytes'],
            'pck_raw_bytes': pck_row['raw_bytes'],
            'pck_gzip6_bytes': pck_row['gzip6_bytes'],
            'js_raw_bytes': js_row['raw_bytes'],
            'js_gzip6_bytes': js_row['gzip6_bytes'],
        },
        'pck_breakdown': pck_breakdown,
        'portal_compliance': limits,
        'files': included_rows,
    }
    (out_dir / 'portal-package-receipt.json').write_text(json.dumps(receipt, indent=2) + '\n', encoding='utf-8')
    return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=DEFAULT_SOURCE)
    parser.add_argument('--out-dir', type=Path, default=DEFAULT_OUT)
    parser.add_argument('--zip-name', default='waddle-wars-itch-html5.zip')
    args = parser.parse_args()
    receipt = package_portal_zip(args.source.resolve(), args.out_dir.resolve(), args.zip_name)
    print(json.dumps({
        'zip_path': receipt['zip_path'],
        'zip_sha256': receipt['zip_sha256'],
        'files': len(receipt['files']),
        'zip_mib': receipt['portal_compliance']['itch_io']['zip_mib'],
        'initial_gzip_mb': receipt['sizes']['initial_gzip6_mb'],
        'itch_compliant': receipt['portal_compliance']['itch_io']['compliant'],
    }, indent=2))


if __name__ == '__main__':
    main()
