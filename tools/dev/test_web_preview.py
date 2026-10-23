import importlib.util
import hashlib
import json
import os
from pathlib import Path
import tempfile
import sys
from types import SimpleNamespace
import unittest
import re
from html.parser import HTMLParser
from unittest.mock import Mock, patch

spec = importlib.util.spec_from_file_location('preview', Path(__file__).with_name('web_preview.py'))
dev = importlib.util.module_from_spec(spec); spec.loader.exec_module(dev)


class PreviewTests(unittest.TestCase):
    def test_emulator_cli_is_explicit_revenuecat_only_and_uses_requested_port(self):
        backend = Mock()
        module = SimpleNamespace(RevenueCatBackend=backend, load_test_key=Mock(return_value='test_fixture_public_key'))
        with patch.dict(sys.modules, {'revenuecat_backend': module}), \
                patch.object(dev, 'server') as serve, patch.object(dev, 'Preview'):
            dev.main(['--revenuecat', '--port', '54621'])
            self.assertIs(backend.call_args.kwargs['allow_android_emulator'], False)
            self.assertEqual(backend.call_args.kwargs['allowed_origins'], ['http://127.0.0.1:54621'])
            dev.main(['--revenuecat', '--revenuecat-android-emulator'])
            self.assertIs(backend.call_args.kwargs['allow_android_emulator'], True)
            self.assertEqual(backend.call_args.kwargs['allowed_origins'], ['http://127.0.0.1:54620'])
            serve.reset_mock(); backend.reset_mock()
            with patch('sys.stderr'), self.assertRaises(SystemExit) as error:
                dev.main(['--revenuecat-android-emulator'])
            self.assertEqual(error.exception.code, 2)
            serve.assert_not_called(); backend.assert_not_called()

    def test_backend_enabled_server_still_binds_loopback_and_starts_no_engine_in_test(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            preview = dev.Preview(root, root/'preview', '/unused', revenuecat=True)
            with patch.object(dev, 'ThreadingHTTPServer') as http, \
                    patch.object(dev.threading, 'Thread') as thread, patch('builtins.print'):
                dev.server(preview, 54620, SimpleNamespace(session_epoch=123))
            self.assertEqual(http.call_args.args[0], ('127.0.0.1', 54620))
            http.return_value.serve_forever.assert_called_once_with()
            http.return_value.server_close.assert_called_once_with()
            thread.return_value.start.assert_called_once_with()
            self.assertTrue(preview.stop.is_set())
            self.assertEqual(preview.status['revenuecat_session_epoch'], 123)

    def test_revenuecat_and_simulator_never_share_saves_fingerprints_or_last_good_build(self):
        modes = ({}, {'local_purchases': True}, {'revenuecat': True})
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            apps = [dev.Preview(root, root/str(i), '/unused', **mode) for i, mode in enumerate(modes)]
            self.assertEqual(len({app.fingerprint() for app in apps}), 3)
            self.assertEqual(len({app.save_identity for app in apps}), 3)
            self.assertEqual(apps[2].save_identity, 'waddle-wars-revenuecat-local')
            for stored in apps:
                dev.atomic_json(stored.current_file, {'id': 'previous',
                    'local_purchase_testing': stored.local_purchases, 'revenuecat_test_store': stored.revenuecat})
                for mode in modes:
                    reopened = dev.Preview(root, stored.work, '/unused', **mode)
                    same = (reopened.local_purchases == stored.local_purchases and reopened.revenuecat == stored.revenuecat)
                    self.assertEqual(reopened.current is not None, same)
            with self.assertRaises(ValueError):
                dev.Preview(root, root/'invalid', '/unused', local_purchases=True, revenuecat=True)

    def test_revenuecat_copy_uses_shared_commerce_and_never_edits_production_config(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)/'source'; root.mkdir()
            for folder in dev.WATCH_DIRS:
                (root/folder).mkdir()
            original = '[application]\nconfig/name="Original"\n[autoload]\nCommerceClient="*res://scripts/commerce/commerce_client.gd"\n[display]\n'
            (root/'project.godot').write_text(original)
            (root/'export_presets.cfg').write_text('production-preset')
            runtime = root/'scripts/commerce'; runtime.mkdir()
            (runtime/'commerce_client.gd').write_text('shared production purchase/restore implementation')
            before = {str(p.relative_to(root)): p.read_bytes() for p in root.rglob('*') if p.is_file()}
            work = Path(tmp)/'preview'
            with patch.object(dev.import_profile, 'apply_to_project', return_value={}):
                rc = dev.Preview(root, work, '/unused', revenuecat=True); rc.sync()
                project = (rc.project/'project.godot').read_text()
                self.assertIn('CommerceClient="*res://_dev_local/revenuecat_context.gd"', project)
                self.assertIn('provider="revenuecat"\nrevenuecat_test_mode=true', project)
                self.assertNotIn('local_test_mode=true', project)
                self.assertFalse((rc.project/'_dev_local/local_commerce.gd').exists())
                context = (rc.project/'_dev_local/revenuecat_context.gd').read_text()
                self.assertIn('extends "res://scripts/commerce/commerce_client.gd"', context)
                overrides = set(re.findall(r'^func (\w+)\(', context, re.M))
                self.assertTrue({'_auth_context', '_dispatch_request'} <= overrides)
                self.assertTrue(overrides.isdisjoint({'purchase', 'restore_purchases', 'owns_product',
                                                      'owns_cosmetic', '_accept_entitlements'}))
                self.assertNotIn('local-commerce-ledger', context)
                self.assertEqual((rc.project/'scripts/commerce/commerce_client.gd').read_bytes(),
                                 (runtime/'commerce_client.gd').read_bytes())
                normal = dev.Preview(root, work, '/unused'); normal.sync()
                self.assertFalse((normal.project/'_dev_local/revenuecat_context.gd').exists())
                self.assertNotIn('revenuecat_test_mode', (normal.project/'project.godot').read_text())
            after = {str(p.relative_to(root)): p.read_bytes() for p in root.rglob('*') if p.is_file()}
            self.assertEqual(before, after)

    def test_revenuecat_export_injection_removes_real_auth_and_only_allows_test_provider_connections(self):
        html = '''<html><head><script>
// Optional Clerk auth for the global leaderboard.
restoreProductionClerk();
</script><script>
// Plain-fetch bridge for the game's API calls:
startProductionCheckout();
</script></head><body><script>const engine = new Engine(GODOT_CONFIG);</script></body></html>'''
        result, receipt = dev.revenuecat_shop_html(html)
        self.assertNotIn('restoreProductionClerk', result)
        self.assertNotIn('startProductionCheckout', result)
        self.assertFalse(receipt['clerk_sdk_enabled'])
        self.assertTrue(receipt['remote_connections_allowed'])
        self.assertEqual(receipt['mode'], 'revenuecat_test_store')
        self.assertEqual(receipt['allowed_providers'], ['RevenueCat Test Store'])
        self.assertEqual(receipt['output_html_sha256'], hashlib.sha256(result.encode()).hexdigest())
        auth = re.search(r'<script data-ww-qa="offline-auth">.*?</script>', result, re.S).group(0)
        self.assertEqual(receipt['served_auth_script_sha256'], hashlib.sha256(auth.encode()).hexdigest())
        class Metadata(HTMLParser):
            policies = []
            def handle_starttag(self, tag, attrs):
                attrs = dict(attrs)
                if tag == 'meta' and attrs.get('http-equiv') == 'Content-Security-Policy':
                    self.policies.append(attrs['content'])
        parser = Metadata(); parser.feed(result)
        self.assertEqual(len(parser.policies), 1)
        directives = dict((part.strip().split(' ', 1) + [''])[:2] for part in parser.policies[0].split(';') if part.strip())
        self.assertEqual(set(directives['connect-src'].split()), {"'self'", 'https://api.revenuecat.com',
                            'https://e.revenue.cat', 'https://sdk.revenuecat-static.com'})
        self.assertEqual(directives['frame-src'], "'none'")
        self.assertEqual(directives['form-action'], "'none'")
        self.assertLess(result.index('src="revenuecat_bridge.js"'), result.index('const engine'))
        self.assertLess(result.index('window.__wwRevenueCatSession'), result.index('const engine'))
        with self.assertRaises(ValueError):
            dev.revenuecat_shop_html('<html><head></head></html>')

    def test_revenuecat_build_includes_official_sdk_bundle_before_publishing(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            app = dev.Preview(root, root/'preview', '/unused', revenuecat=True)
            calls = []
            def build(command, **_kwargs):
                calls.append(command)
                if '--export-release' in command:
                    stage = Path(command[-1]).parent
                    html = '<html><head><script>\n// Optional Clerk auth for the global leaderboard.\nrealAuth();\n</script><script>\n// Plain-fetch bridge for the game\'s API calls:\nrealAPI();\n</script></head><body><script>const engine = new Engine(GODOT_CONFIG);</script></body></html>'
                    (stage/'index.html').write_text(html)
                    for name in ('index.js', 'index.pck', 'index.wasm'):
                        (stage/name).write_text('complete-export')
                elif command[0] == 'node':
                    Path(command[-1]).write_text('official-sdk-bundle')
            with patch.object(app, 'sync'), patch.object(app, 'fingerprint', return_value='frozen'), \
                    patch.object(dev.subprocess, 'run', side_effect=build), \
                    patch.object(dev.import_profile, 'verify_pack', return_value={}), \
                    patch.object(dev.pack_memory, 'apply', return_value={}):
                app.build('frozen')
            self.assertIsNone(app.status['error'])
            self.assertTrue(app.current['revenuecat_test_store'])
            self.assertFalse(app.current['local_purchase_testing'])
            stage = app.builds/app.current['id']
            self.assertEqual((stage/'revenuecat_bridge.js').read_text(), 'official-sdk-bundle')
            self.assertIn('src="revenuecat_bridge.js"', (stage/'index.html').read_text())
            final_html_sha256 = hashlib.sha256((stage/'index.html').read_bytes()).hexdigest()
            self.assertEqual(app.current['served_html_sha256'], final_html_sha256)
            self.assertEqual(app.current['network_isolation']['output_html_sha256'], final_html_sha256)
            published = json.loads((stage/'dev-build.json').read_text())
            self.assertEqual(published['served_html_sha256'], final_html_sha256)
            self.assertEqual(sum(command[0] == 'node' for command in calls), 1)

    def test_payment_modes_have_separate_fingerprints_and_no_cross_mode_fallback(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            normal = dev.Preview(root, root/'normal', '/unused')
            local = dev.Preview(root, root/'local', '/unused', local_purchases=True)
            self.assertNotEqual(normal.fingerprint(), local.fingerprint())
            dev.atomic_json(local.current_file, {'id': 'test', 'local_purchase_testing': True})
            reopened = dev.Preview(root, root/'local', '/unused')
            self.assertIsNone(reopened.current)
            self.assertEqual(local.save_identity, 'waddle-wars-shop-local')

    def test_local_shop_injection_changes_only_copy_and_removes_adapter_when_disabled(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)/'source'; root.mkdir()
            for folder in dev.WATCH_DIRS:
                (root/folder).mkdir()
            config = '[application]\nconfig/name="Original"\n[autoload]\nCommerceClient="*res://scripts/commerce/commerce_client.gd"\n[display]\n'
            (root/'project.godot').write_text(config)
            (root/'export_presets.cfg').write_text('production-preset')
            work = Path(tmp)/'build'
            with patch.object(dev.import_profile, 'apply_to_project', return_value={}):
                local = dev.Preview(root, work, '/unused', local_purchases=True)
                local.sync()
                copied = (local.project/'project.godot').read_text()
                self.assertIn('CommerceClient="*res://_dev_local/local_commerce.gd"', copied)
                self.assertIn('local_test_mode=true', copied)
                self.assertIn('config/custom_user_dir_name="waddle-wars-shop-local"', copied)
                self.assertEqual((root/'project.godot').read_text(), config)
                self.assertEqual((root/'export_presets.cfg').read_text(), 'production-preset')
                normal = dev.Preview(root, work, '/unused')
                normal.sync()
                self.assertNotIn('local_test_mode', (normal.project/'project.godot').read_text())
                self.assertFalse((normal.project/'_dev_local/local_commerce.gd').exists())

    def test_local_shop_strips_real_auth_and_fences_remote_connections(self):
        html = '''<html><head><script>
// Optional Clerk auth for the global leaderboard.
secretSessionRestore();
</script><script>
// Plain-fetch bridge for the game's API calls:
realPayments();
</script></head><body>game</body></html>'''
        isolated, receipt = dev.local_shop_html(html)
        self.assertNotIn('secretSessionRestore', isolated)
        self.assertNotIn('realPayments', isolated)
        self.assertIn("connect-src 'self'", isolated)
        self.assertIn("frame-src 'none'", isolated)
        self.assertFalse(receipt['remote_connections_allowed'])
        self.assertFalse(receipt['clerk_sdk_enabled'])
        self.assertEqual(receipt['mode'], 'local_purchase_testing')
        with self.assertRaises(ValueError):
            dev.local_shop_html('<html><head></head></html>')

    def test_hold_serves_current_until_coordinated_edits_are_released(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp)
            app = dev.Preview(p, p, '/unused/godot')
            marker = p / 'hold-builds'; marker.touch()
            waits = 0
            def wait(_seconds):
                nonlocal waits
                waits += 1
                if waits == 1:
                    self.assertTrue(app.status['held'])
                    marker.unlink()
            def build(_signature):
                self.assertFalse(app.status['held'])
                app.stop.set()
            with patch.object(app.stop, 'wait', side_effect=wait), \
                    patch.object(dev, 'inventory', return_value='changed') as scan, \
                    patch.object(dev.time, 'monotonic', side_effect=[0, 2]), \
                    patch.object(app, 'build', side_effect=build) as rebuild:
                app.watch()
            self.assertEqual(scan.call_count, 2)
            rebuild.assert_called_once_with('changed')

    def test_debounce_and_failed_signature_do_not_build_forever(self):
        d = dev.Debounce(1)
        self.assertFalse(d.observe('a', 0))
        self.assertFalse(d.observe('b', .8))
        self.assertFalse(d.observe('b', 1.3))
        self.assertTrue(d.observe('b', 1.81))
        self.assertEqual(d.start(), 'b')
        self.assertFalse(d.observe('b', 20))
        self.assertFalse(d.observe('c', 21))
        self.assertTrue(d.observe('c', 23))

    def test_watch_real_changes_ignores_generated_exports_and_qa(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp); (p/'scripts').mkdir(); (p/'scripts/a.gd').write_text('first')
            first = dev.inventory(p)
            (p/'qa_shots').mkdir(); (p/'qa_shots/shot.png').write_text('ignored')
            (p/'build').mkdir(); (p/'build/export.pck').write_text('ignored')
            self.assertEqual(first, dev.inventory(p))
            (p/'scripts/a.gd').write_text('second')
            self.assertNotEqual(first, dev.inventory(p))
            second = dev.inventory(p); (p/'scripts/a.gd').unlink()
            self.assertNotEqual(second, dev.inventory(p))

    def test_publish_only_complete_current_success_and_discard_stale(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp); builds = p/'builds'; builds.mkdir(); current = p/'current.json'
            dev.atomic_json(current, {'id':'good'})
            stale = builds/'.staging-stale'; stale.mkdir(); (stale/'index.pck').write_text('partial')
            self.assertFalse(dev.publish(stale, builds, current, {'id':'stale'}, 'a','b'))
            self.assertEqual(json.loads(current.read_text()), {'id':'good'})
            self.assertFalse(stale.exists())
            valid = builds/'.staging-next'; valid.mkdir(); (valid/'index.pck').write_text('complete')
            self.assertTrue(dev.publish(valid, builds, current, {'id':'next'}, 'b','b'))
            self.assertEqual(json.loads(current.read_text()), {'id':'next'})
            self.assertEqual((builds/'next/index.pck').read_text(), 'complete')

    def test_import_profile_and_helpers_are_content_bound_even_with_same_mtime(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name in ('tools/release/web_import_profile.py', 'tools/release/web_pack_memory.py', 'data/web/ui_import_profile.json'):
                path = root/name; path.parent.mkdir(parents=True, exist_ok=True); path.write_text('AAAA')
                before = dev.inventory(root); stamp = path.stat()
                path.write_text('BBBB'); os.utime(path, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
                self.assertNotEqual(before, dev.inventory(root))

    def test_over_budget_pack_is_never_published_or_shell_patched(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp); dev.atomic_json(root/'current.json', {'id':'good','source_fingerprint':'old'})
            app = dev.Preview(root, root, '/unused/godot')
            def export(command, **_kwargs):
                if '--export-release' in command:
                    destination = Path(command[-1]).parent
                    for name in ('index.html','index.js','index.pck','index.wasm'):
                        (destination/name).write_text('fake-export')
            with patch.object(app, 'sync'), patch.object(dev.subprocess, 'run', side_effect=export), \
                    patch.object(dev.import_profile, 'verify_pack', side_effect=ValueError('Web pack exceeds audited budget')), \
                    patch.object(dev.pack_memory, 'apply') as memory:
                app.build('new')
            memory.assert_not_called()
            self.assertEqual(json.loads((root/'current.json').read_text())['id'], 'good')
            self.assertIn('exceeds audited budget', app.status['error'])
            self.assertEqual(list((root/'builds').iterdir()), [])

    def test_export_failure_keeps_good_manifest(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp); dev.atomic_json(p/'current.json', {'id':'good','source_fingerprint':'old'})
            app = dev.Preview(p, p, '/missing/godot')
            with patch.object(app, 'sync'), patch.object(dev.subprocess, 'run', side_effect=RuntimeError('compile failed')):
                app.build('new')
            self.assertEqual(json.loads((p/'current.json').read_text())['id'], 'good')
            self.assertFalse(app.status['building'])
            self.assertIn('compile failed', app.status['error'])
            self.assertEqual(list((p/'builds').iterdir()), [])

    def test_shell_injection_fails_closed_if_export_template_changes(self):
        with self.assertRaises(RuntimeError): dev.inject_runtime('<html/>', 'bridge')
        with self.assertRaises(RuntimeError): dev.inject_runtime('const engine = new Engine(GODOT_CONFIG);'*2, 'bridge')
        self.assertIn('bridge', dev.inject_runtime('const engine = new Engine(GODOT_CONFIG);', 'bridge'))

if __name__ == '__main__': unittest.main()
