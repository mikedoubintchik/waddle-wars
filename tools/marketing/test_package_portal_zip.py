import pathlib
import re
import subprocess
import tempfile
import unittest
import zipfile

from package_portal_zip import package_portal_zip, rewrite_portal_index

ROOT = pathlib.Path(__file__).resolve().parents[2]


def _find_live_build_dir() -> pathlib.Path:
    preferred = ROOT / 'build/web-fallback-ux-20261220/build'
    if (preferred / 'index.html').is_file():
        return preferred
    candidates = sorted(
        (p for p in (ROOT / 'build').glob('web-*/build') if (p / 'index.html').is_file()),
        key=lambda p: p.stat().st_mtime,
        reverse=True,
    )
    return candidates[0] if candidates else preferred


LIVE_BUILD_DIR = _find_live_build_dir()
LIVE_INDEX = LIVE_BUILD_DIR / 'index.html'


class PackagePortalZipTests(unittest.TestCase):
    def test_rewrite_portal_index_against_dec20_build(self):
        self.assertTrue(LIVE_INDEX.is_file(), f'Missing fixture: {LIVE_INDEX}')
        src = LIVE_INDEX.read_text(encoding='utf-8')
        # Sanity check fixture really uses the Dec 20 scheduleClerk + production Clerk tokens.
        self.assertIn('scheduleClerk', src)
        self.assertIn('clerk.waddlewars.io', src)
        self.assertIn('pk_live_', src)

        rewritten = rewrite_portal_index(src)
        lowered = rewritten.lower()
        for forbidden in (
            '<base ',
            'clerk',
            'pk_live_',
            '"ensurecrossoriginisolationheaders":true',
        ):
            self.assertNotIn(forbidden, lowered, f'Found forbidden token: {forbidden}')
        self.assertIn('"ensureCrossOriginIsolationHeaders":false', rewritten)
        self.assertIn('loaderStage: function () { return false; }', rewritten)
        self.assertIn('markAppOpen: function () { return false; }', rewritten)
        self.assertIn('window.__ww_auth', rewritten)

        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = pathlib.Path(tmp)
            for idx, script in enumerate(re.findall(r'<script[^>]*>(.*?)</script>', rewritten, re.S)):
                if not script.strip():
                    continue
                js_path = tmp_dir / f'inline-{idx}.js'
                js_path.write_text(script, encoding='utf-8')
                proc = subprocess.run(['node', '--check', str(js_path)], capture_output=True, text=True)
                self.assertEqual(proc.returncode, 0, f'Inline script {idx} failed syntax check: {proc.stderr}')

    def test_package_portal_zip_is_neutral_and_under_45mb(self):
        self.assertTrue(LIVE_BUILD_DIR.is_dir(), f'Missing fixture dir: {LIVE_BUILD_DIR}')
        with tempfile.TemporaryDirectory() as tmp:
            receipt = package_portal_zip(LIVE_BUILD_DIR, pathlib.Path(tmp), 'test-portal.zip')
            zip_path = pathlib.Path(receipt['zip_path'])
            self.assertTrue(zip_path.is_file())
            self.assertTrue(receipt['portal_compliance']['itch_io']['compliant'])
            # Check both compressed ZIP size and initial gzip-6 load stay under 45 MB (45,000,000 bytes).
            self.assertLess(zip_path.stat().st_size, 45_000_000)
            self.assertLess(receipt['sizes']['initial_gzip6_bytes'], 45_000_000)
            with zipfile.ZipFile(zip_path, 'r') as zf:
                self.assertIsNone(zf.testzip())
                html = zf.read('index.html').decode('utf-8')
            lowered = html.lower()
            for forbidden in ('<base ', 'clerk', 'pk_live_', '"ensurecrossoriginisolationheaders":true'):
                self.assertNotIn(forbidden, lowered, f'Zipped index.html leaked token: {forbidden}')


if __name__ == '__main__':
    unittest.main()
