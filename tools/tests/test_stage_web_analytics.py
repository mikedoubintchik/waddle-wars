import importlib.util
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('stage_web_analytics', ROOT / 'tools/stage_web_analytics.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

class StageTests(unittest.TestCase):
    def test_actual_export_assets_and_build_stamp(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory)
            (target / 'index.html').write_text("var build = 'web-unversioned';")
            module.stage(target, 'release-123')
            self.assertIn("'release-123'", (target / 'index.html').read_text())
            self.assertIn("build: 'release-123'", (target / 'oauth-home.html').read_text())
            for name in ('analytics.js', 'oauth-privacy.html', 'native/privacy.html', 'native/delete-data.html'):
                self.assertEqual((target / name).read_bytes(), (ROOT / 'web' / name).read_bytes())
            self.assertIn('src="/analytics.js"', (target / 'oauth-home.html').read_text())

    def test_build_cannot_inject_script(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaises(ValueError):
                module.stage(Path(directory), "x';alert(1)")
            self.assertEqual(list(Path(directory).iterdir()), [])

    def test_deployment_preserves_native_policy_path(self):
        script = (ROOT / 'tools/deploy_cloudflare.sh').read_text()
        self.assertIn('tools/stage_web_analytics.py --output build/web', script)
        self.assertIn('build/web/native/privacy.html build/web/native/delete-data.html; do', script)
        self.assertIn('b=${f#build/web/}', script)

if __name__ == '__main__':
    unittest.main()
