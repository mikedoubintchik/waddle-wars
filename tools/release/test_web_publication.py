#!/usr/bin/env python3
"""Immutable Web orchestration tests; fake export/HTTP/R2 store, no remote writes."""
from contextlib import nullcontext, redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from urllib.parse import unquote, urlparse
from unittest.mock import patch
import datetime
import hashlib
import io
import json
import shutil
import subprocess
import tempfile
import threading
import unittest

import prepare_web_release as prepare
import publish_web_candidate as publish

REPO = Path(__file__).resolve().parents[2]
REAL_RUN = subprocess.run


def digest(data):
    return hashlib.sha256(data).hexdigest()


def save_json(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n')


class FakeHTTPResponse:
    def __init__(self, status, body=b'', headers=None):
        self.status = status
        self._buf = io.BytesIO(body)
        self.headers = headers or {}

    def read(self, amt=None):
        return self._buf.read() if amt is None else self._buf.read(amt)


class FakeHTTPSStore:
    """In-memory keep-alive HTTPS server stub for both play host and R2 REST API."""
    def __init__(self, remote, prefix):
        self.remote = remote
        self.prefix = prefix
        self.lock = threading.Lock()
        self.requests = []
        self.connections_opened = []
        self.corrupt_read = None
        self.head_overrides = []
        self.get_overrides = []
        self.put_overrides = []
        self.put_errors = []
        self.head_errors = []

    def open_connection(self, host, timeout=30):
        store = self

        class Conn:
            def __init__(self):
                self.host = host
                self.timeout = timeout
                self.closed = False
                self._last_resp = None
                with store.lock:
                    store.connections_opened.append(host)

            def request(self, method, path, body=None, headers=None):
                headers = dict(headers or {})
                payload = None
                if body is not None:
                    payload = body.read() if hasattr(body, 'read') else body
                with store.lock:
                    store.requests.append((host, method, path, headers, len(payload) if payload is not None else 0))
                    if host == publish.PLAY_HOST:
                        key = unquote(urlparse('https://' + host + path).path.lstrip('/'))
                        if method == 'HEAD':
                            assert headers.get('Accept') == '*/*'
                            assert headers.get('Accept-Encoding') == 'identity'
                            assert headers.get('Cache-Control') == 'no-cache'
                            if store.head_errors:
                                err = store.head_errors.pop(0)
                                raise err
                            if store.head_overrides:
                                status = store.head_overrides.pop(0)
                                self._last_resp = FakeHTTPResponse(status, b'')
                                return
                            status = 200 if key in store.remote else 404
                            self._last_resp = FakeHTTPResponse(status, b'')
                            return
                        if method == 'GET':
                            assert headers.get('Accept') == '*/*'
                            assert headers.get('Accept-Encoding') == 'identity'
                            assert headers.get('Cache-Control') == 'no-cache'
                            if store.get_overrides:
                                status, custom_body = store.get_overrides.pop(0)
                                self._last_resp = FakeHTTPResponse(status, custom_body)
                                return
                            if key == store.prefix + 'index.pck' and (store.prefix + 'index.pck.parts.json') in store.remote:
                                spec = json.loads(store.remote[store.prefix + 'index.pck.parts.json'])
                                data = b''.join(store.remote[part['key']] for part in spec['parts'])
                            elif key in store.remote:
                                data = store.remote[key]
                            else:
                                self._last_resp = FakeHTTPResponse(404, b'')
                                return
                            if key == store.corrupt_read:
                                data = b'corrupt'
                            self._last_resp = FakeHTTPResponse(200, data)
                            return
                    elif host == publish.R2_API_HOST:
                        marker = f'/objects/'
                        assert f'/r2/buckets/{publish.R2_BUCKET}/objects/' in path
                        key = unquote(path.split(marker, 1)[1])
                        if method == 'PUT':
                            if store.put_errors:
                                err = store.put_errors.pop(0)
                                raise err
                            if store.put_overrides:
                                status, resp_body = store.put_overrides.pop(0)
                                self._last_resp = FakeHTTPResponse(status, resp_body)
                                return
                            store.remote[key] = payload
                            self._last_resp = FakeHTTPResponse(
                                200,
                                json.dumps({'success': True, 'result': {'key': key, 'size': len(payload)}}).encode(),
                            )
                            return
                raise AssertionError(f'Unexpected request: {host} {method} {path}')

            def getresponse(self):
                return self._last_resp

            def close(self):
                self.closed = True

        return Conn()


class PreparationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / 'source'
        self.root.mkdir()
        self.out = Path(self.temp.name) / 'candidate'
        self.commands = []
        self.export_hook = None
        self.scope_error = None
        self.scope_checked = False
        files = {
            'project.godot': '[application]\nconfig/name="Fixture"\n[leaderboard]\nenvironment="staging"\n',
            'scripts/utilities/game_config.gd': 'const BUILD_ID: String = "source-build"\n',
            'web/analytics.js': 'window.fixtureAnalytics = true;',
            'web/asset_cache.js': 'window.fixtureAssetCache = true;',
            'web/loading_scheduler.js': 'window.fixtureLoadingScheduler = true;',
            'web/oauth-home.html': "<html><script>var options = {build: 'homepage-analytics-v1'};</script></html>",
            'web/oauth-privacy.html': '<html>Browser disclosure</html>',
            'web/native/privacy.html': '<html>Native disclosure</html>',
            'web/native/delete-data.html': '<html>Deletion instructions</html>',
            'web/share.png': 'fixture-share',
        }
        for name, data in files.items():
            target = self.root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(data)
        for name in ('prepare_web_release.py', 'native_release.py', 'publish_web_candidate.py', 'web_import_profile.py',
                     'web_diet_profile.py', 'web_pack_memory.py', 'web_startup_loader.py', 'serial_import.py'):
            target = self.root / 'tools/release' / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(REPO / 'tools/release' / name, target)
        target = self.root / 'tools/art/release_scope.py'
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(REPO / 'tools/art/release_scope.py', target)
        for name in ('sync_web_analytics.py', 'sync_web_asset_cache.py', 'sync_web_loading_scheduler.py', 'stage_web_analytics.py'):
            shutil.copyfile(REPO / 'tools' / name, self.root / 'tools' / name)
        sync = prepare.module('fixture_sync', self.root / 'tools/sync_web_analytics.py')
        cache_sync = prepare.module('fixture_cache_sync', self.root / 'tools/sync_web_asset_cache.py')
        preset = cache_sync.render('html/head_include=""\n', files['web/asset_cache.js'])
        scheduler_sync = prepare.module('fixture_scheduler_sync', self.root / 'tools/sync_web_loading_scheduler.py')
        preset = scheduler_sync.render(preset, files['web/loading_scheduler.js'])
        (self.root / 'export_presets.cfg').write_text(sync.render(preset, files['web/analytics.js']))
        self.real_module = prepare.module
        self.addCleanup(patch.stopall)
        patch.object(prepare, 'ROOT', self.root).start()
        patch.object(prepare, 'module', side_effect=self.load_module).start()
        patch.object(prepare.subprocess, 'run', side_effect=self.run_command).start()

    def check_scope(self, root):
        self.assertEqual(root, self.root)
        self.scope_checked = True
        if self.scope_error:
            raise self.scope_error
        return {'fixture': True}

    def load_module(self, name, path):
        if name == 'release_art_scope_preflight':
            return SimpleNamespace(load_scope=self.check_scope)
        if name == 'release_inventory':
            return SimpleNamespace(snapshot=lambda root: {'fingerprint': 'f' * 64})
        if name == 'release_web_preset':
            return SimpleNamespace(_preset_sections=lambda text: {
                'preset.4': 'name="Web"\nscript_export_mode=2\nexclude_filter="tests/*,qa_shots/*,art_src/*"',
                'preset.4.options': 'html/head_include=""'})
        if name == 'release_import_profile':
            def stage_optional_art(project, build, profile, root):
                target = build / 'body_fixture__cap__none__none.webp'
                target.write_bytes(b'fixture-original-outfit')
                return {'outfits': {target.name: {'bytes': target.stat().st_size,
                                                   'sha256': prepare.sha(target)}}}

            def verify_pack(*args, **kwargs):
                self.assertTrue(kwargs['split_optional_art'])
                self.assertTrue(kwargs['trimmed_startup_art'])
                return {'verified_textures': 0}

            return SimpleNamespace(apply_to_project=lambda *args: {'fixture': True},
                                   stage_optional_art=stage_optional_art,
                                   trim_startup_art=lambda *args: {'fixture': True}, verify_pack=verify_pack,
                                   load_profile=lambda *args: {'assets': []},
                                   optional_outfit_rows=lambda *args: [],
                                   COURSE_POSTER_ROOT=Path('assets/art/ui/course_posters'),
                                   COURSE_POSTERS=(),
                                   STARTUP_ART_EXCLUSIONS=(),
                                   WEB_ICON_DESTINATION='assets/icons/web_release_icon.png')
        if name == 'release_diet_profile':
            return SimpleNamespace(
                apply_web_diet_to_project=lambda *args: {'fixture': True},
                verify_web_diet_pack=lambda *args, **kwargs: {'verified_textures': 0},
            )
        if name == 'release_pack_memory':
            return SimpleNamespace(apply=lambda path: {'fixture': True})
        if name == 'release_startup_loader':
            def repair_loader(path):
                path.write_text(path.read_text() + '\nvar startupRepairApplied = true;\n')
                return {'output_sha256': digest(path.read_bytes())}
            return SimpleNamespace(apply=repair_loader)
        if name == 'release_serial_import':
            return SimpleNamespace(isolated_serial_import=lambda *args: nullcontext({}))
        return self.real_module(name, path)

    def run_command(self, command, **kwargs):
        command = [str(value) for value in command]
        self.commands.append(command)
        if command[0] == 'fixture-godot':
            kwargs['stdout'].write('Fixture export/import, no engine executed\n')
            if '--export-release' in command:
                build = Path(command[-1]).parent
                (build / 'index.html').write_text(
                    "<html><head><script>var build = 'web-unversioned';</script></head>"
                    '<body><img id="status-splash" src="index.png" alt="">'
                    "<script>function displayFailureNotice() { setStatusMode('notice'); }</script>"
                    "</body></html>"
                )
                (build / 'index.js').write_text('var fixtureEngine = true;')
                (build / 'index.pck').write_bytes(b'fixture-packed-bytes')
                if self.export_hook:
                    self.export_hook()
            return subprocess.CompletedProcess(command, 0)
        return REAL_RUN(command, **kwargs)

    def prepare(self, out=None):
        with redirect_stdout(io.StringIO()):
            prepare.prepare(out or self.out, 'fixture-godot')

    def test_notices_staged_and_recursively_frozen_with_exact_build_identity(self):
        self.prepare()
        manifest = json.loads((self.out / 'candidate-artifacts.json').read_text())
        source = json.loads((self.out / 'candidate-source.json').read_text())
        build_id = manifest['build_id']
        self.assertEqual(source['release_identity'], manifest['release_identity'])
        self.assertEqual(source['web_static_inputs_sha256'], manifest['web_static_inputs_sha256'])
        self.assertEqual(source['tooling_sha256'][prepare.STARTUP_HELPER], prepare.sha(self.root / prepare.STARTUP_HELPER))
        repaired = self.out / 'build/index.js'
        self.assertIn('startupRepairApplied', repaired.read_text())
        self.assertEqual(manifest['files']['index.js']['sha256'], prepare.sha(repaired))
        for name in ('analytics.js', 'oauth-home.html', 'oauth-privacy.html', 'native/privacy.html', 'native/delete-data.html'):
            path = self.out / 'build' / name
            self.assertEqual(manifest['files'][name]['sha256'], prepare.sha(path))
            self.assertEqual(manifest['files'][name]['key'], f'releases/{build_id}/{name}')
            self.assertIn(name, manifest['upload_names'])
            self.assertEqual(source['web_static_inputs_sha256']['web/' + name], prepare.sha(self.root / 'web' / name))
        self.assertIn("build: '" + build_id + "'", (self.out / 'build/oauth-home.html').read_text())
        self.assertIn("var build = '" + build_id + "'", (self.out / 'build/index.html').read_text())
        shell = (self.out / 'build/index.html').read_text()
        self.assertNotIn('<link rel="preload" href="index.wasm"', shell)
        self.assertIn('id="status-splash" data-src="index.png"', shell)
        self.assertNotRegex(shell, r'\ssrc="index\.png"')
        self.assertIn('splash.src = splash.dataset.src', shell)
        self.assertNotIn('web-unversioned', (self.out / 'script-0.js').read_text())
        self.assertIn('source-build', (self.root / 'scripts/utilities/game_config.gd').read_text())
        self.assertIn('homepage-analytics-v1', (self.root / 'web/oauth-home.html').read_text())
        self.assertEqual(self.commands[0][-1], '--check')
        self.assertIn('index.pck', manifest['upload_names'])
        self.assertNotIn('index.pck.parts.json', manifest['files'])
        outfit = 'body_fixture__cap__none__none.webp'
        outfit_sha = digest(b'fixture-original-outfit')
        self.assertIn(outfit, manifest['upload_names'])
        self.assertEqual(manifest['files'][outfit]['key'], f'shared/outfits/{outfit_sha}.webp')
        self.assertEqual(manifest['files'][outfit]['sha256'], outfit_sha)
        publish.validate_manifest(self.out / 'build', manifest)
        self.assertTrue(manifest['normal_audio'])
        self.assertFalse(manifest['qa_bridge'])
        identity = digest(json.dumps({'source': source['source']['fingerprint'], 'tooling': source['tooling_sha256'],
                                     'import_sidecars': source['source_import_sidecars_sha256'],
                                     'web_static_inputs': source['web_static_inputs_sha256'],
                                     'leaderboard': prepare.release_channels.leaderboard_release_fields('production')}, sort_keys=True).encode())
        self.assertEqual(identity, source['release_identity'])
        self.assertEqual(manifest['leaderboard_environment'], 'production')
        self.assertEqual(manifest['project_release_sha256'], publish.sha(self.out / 'project/project.godot'))
        self.assertIn('environment="staging"', (self.root / 'project.godot').read_text())
        self.assertIn('environment="production"', (self.out / 'project/project.godot').read_text())

    def test_notice_edit_changes_identity_even_with_same_game_fingerprint(self):
        self.prepare()
        before = json.loads((self.out / 'candidate-artifacts.json').read_text())
        (self.root / 'web/native/privacy.html').write_text('<html>Corrected native disclosure</html>')
        second = Path(self.temp.name) / 'second'
        self.prepare(second)
        after = json.loads((second / 'candidate-artifacts.json').read_text())
        self.assertEqual(before['source_fingerprint'], after['source_fingerprint'])
        self.assertNotEqual(before['build_id'], after['build_id'])
        self.assertNotEqual(before['release_identity'], after['release_identity'])

    def test_stale_release_scope_fails_before_copy_or_engine(self):
        self.scope_error = ValueError('Release scope dependency guard changed: scripts/utilities/scene_router.gd')
        with self.assertRaisesRegex(ValueError, 'dependency guard changed'):
            self.prepare()
        self.assertTrue(self.scope_checked)
        self.assertFalse(self.out.exists())
        self.assertEqual(self.commands, [])

    def test_stale_embedded_analytics_fails_before_copy_or_engine(self):
        (self.root / 'web/analytics.js').write_text('window.changedAnalytics = true;')
        with self.assertRaises(subprocess.CalledProcessError):
            self.prepare()
        self.assertFalse(self.out.exists())
        self.assertEqual(len(self.commands), 1)

    def test_notice_change_during_export_cannot_freeze_manifest(self):
        self.export_hook = lambda: (self.root / 'web/native/privacy.html').write_text('changed during export')
        with self.assertRaisesRegex(AssertionError, 'Web static inputs changed'):
            self.prepare()
        self.assertFalse((self.out / 'candidate-artifacts.json').exists())

    def test_optional_outfit_change_during_export_cannot_freeze_manifest(self):
        self.export_hook = lambda: (self.out / 'build/body_fixture__cap__none__none.webp').write_bytes(b'changed')
        with self.assertRaisesRegex(ValueError, 'Optional Web asset changed'):
            self.prepare()
        self.assertFalse((self.out / 'candidate-artifacts.json').exists())

    def test_new_copied_static_asset_during_export_cannot_freeze_manifest(self):
        self.export_hook = lambda: (self.root / 'web/favicon.ico').write_bytes(b'new')
        with self.assertRaisesRegex(AssertionError, 'Web static inputs changed'):
            self.prepare()
        self.assertFalse((self.out / 'candidate-artifacts.json').exists())

    def test_staging_tool_change_during_export_cannot_freeze_manifest(self):
        script = self.root / 'tools/stage_web_analytics.py'
        self.export_hook = lambda: script.write_text(script.read_text() + '\n# changed\n')
        with self.assertRaisesRegex(AssertionError, 'Release tooling changed'):
            self.prepare()
        self.assertFalse((self.out / 'candidate-artifacts.json').exists())

    def test_recursive_inventory_refuses_symlink(self):
        build = Path(self.temp.name) / 'build'
        build.mkdir()
        (build / 'native').symlink_to(self.root / 'web/native', target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'Symlink'):
            prepare.artifact_inventory(build, 'releases/test/')

    def test_shared_outfit_inventory_rejects_unsafe_name(self):
        build = Path(self.temp.name) / 'build'
        build.mkdir()
        (build / 'index.html').write_bytes(b'hi')
        with self.assertRaisesRegex(ValueError, 'Unsafe shared outfit filename'):
            prepare.artifact_inventory(build, 'releases/test/', shared_outfits={'index.html'})


class PublicationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.candidate = Path(self.temp.name) / 'candidate'
        self.build = self.candidate / 'build'
        self.build.mkdir(parents=True)
        self.prefix = 'releases/web-test-fixture/'
        pack = b'fixture-pack'
        self.outfit_name = 'body_classic__hat_beanie__none__none.webp'
        self.outfit_bytes = b'fixture-outfit-webp'
        self.outfit_key = f'shared/outfits/{digest(self.outfit_bytes)}.webp'
        files = {
            'index.html': b'<html><head><base href="/releases/web-test-fixture/"></head></html>',
            'index.js': b'var game = true;', 'index.pck': pack, 'index.pck.part0': pack,
            'index.pck.parts.json': json.dumps({'parts': [{'key': self.prefix + 'index.pck.part0'}]}).encode(),
            'analytics.js': b'var analytics = true;', 'oauth-home.html': b'home',
            'oauth-privacy.html': b'web disclosure', 'native/privacy.html': b'native disclosure',
            self.outfit_name: self.outfit_bytes,
        }
        for name, data in files.items():
            path = self.build / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        self.manifest = {
            'build_id': 'web-test-fixture',
            'prefix': self.prefix,
            'source_fingerprint': 'f' * 64,
            'files': prepare.artifact_inventory(self.build, self.prefix, shared_outfits={self.outfit_name}),
            'upload_names': sorted(set(files) - {'index.pck'}),
            'normal_audio': True,
            'qa_bridge': False,
            'pack_reassembly_verified': True,
        }
        self.project = self.candidate / 'project'
        self.project.mkdir()
        (self.project / 'project.godot').write_text('[leaderboard]\nenvironment="production"\n')
        self.manifest.update(prepare.release_channels.leaderboard_release_fields('production'))
        self.manifest['project_release_sha256'] = publish.sha(self.project / 'project.godot')
        self.manifest_path = self.candidate / 'candidate-artifacts.json'
        self.save_manifest()
        self.remote = {'index.html': b'<html>exact previous root</html>'}
        self.previous_root = self.remote['index.html']
        self.calls = []
        self.gallery_hook = None
        self.browser = Path(self.temp.name) / 'browser.json'
        save_json(self.browser, {'build_id': self.manifest['build_id'], 'accepted': True})
        self.gallery = Path(self.temp.name) / 'gallery'
        self.gallery.mkdir()
        save_json(self.gallery / 'capture-request.json', {'end_fingerprint': 'f' * 64})
        self.store = FakeHTTPSStore(self.remote, self.prefix)
        self.auth_value = ('a' * 32, 'secret-token-never-logged', 'env')
        self.addCleanup(patch.stopall)
        self.addCleanup(publish.close_thread_connections)
        patch.object(publish, 'run', side_effect=self.run_command).start()
        patch.object(publish, '_open_https_connection', side_effect=self.store.open_connection).start()
        patch.object(publish, 'resolve_r2_api_auth', side_effect=lambda *args: self.auth_value).start()
        patch.object(publish.time, 'sleep', return_value=None).start()

    def save_manifest(self):
        save_json(self.manifest_path, self.manifest)

    def run_command(self, command, log):
        command = [str(value) for value in command]
        self.calls.append(command)
        log.parent.mkdir(parents=True, exist_ok=True)
        log.write_text('local fake object store\n')
        if 'r2' in command:
            operation = command[command.index('object') + 1]
            key = command[command.index(operation) + 1].removeprefix('waddle-wars-web/')
            file = Path(command[command.index('--file') + 1])
            if operation == 'put':
                self.remote[key] = file.read_bytes()
            else:
                file.write_bytes(self.remote[key])
        elif 'delivery-delta' in command:
            if self.gallery_hook:
                self.gallery_hook()
        else:
            self.fail('Unexpected command: ' + repr(command))

    def stage(self):
        publish.close_thread_connections()
        with redirect_stdout(io.StringIO()):
            publish.publish(self.candidate, 'stage')

    def promote(self, expected=None):
        with redirect_stdout(io.StringIO()):
            publish.publish(self.candidate, 'promote', self.browser, self.gallery,
                            expected or digest(self.previous_root))

    def root_puts(self):
        return [call for call in self.calls if 'put' in call and 'waddle-wars-web/index.html' in call]

    def rest_puts(self):
        return [req for req in self.store.requests if req[0] == publish.R2_API_HOST and req[1] == 'PUT']

    def test_rest_upload_readback_shared_outfit_and_manifest_receipt(self):
        self.stage()
        self.assertEqual(self.remote[self.prefix + 'native/privacy.html'], b'native disclosure')
        self.assertEqual(self.remote[self.outfit_key], self.outfit_bytes)
        self.assertNotIn(self.prefix + self.outfit_name, self.remote)
        self.assertFalse(self.calls, 'REST upload path must not spawn wrangler for staging')
        log = self.candidate / 'deployment/native/privacy.html.upload.log'
        self.assertTrue(log.is_file())
        self.assertNotIn('secret-token-never-logged', log.read_text())
        self.assertTrue(log.with_name('privacy.html.verify.log').is_file())
        self.assertFalse(log.with_name('privacy.html.download').exists())
        outfit_put = next(req for req in self.rest_puts() if self.outfit_key in req[2])
        self.assertEqual(outfit_put[3]['Content-Type'], 'image/webp')
        native_put = next(req for req in self.rest_puts() if (self.prefix + 'native/privacy.html') in req[2])
        self.assertEqual(native_put[3]['Content-Type'], 'text/html')
        # Persistent keep-alive connections must be reused across requests (fewer opens than total requests).
        self.assertLess(len(self.store.connections_opened), len(self.store.requests))
        receipt = json.loads((self.candidate / 'deployment/verified.json').read_text())
        self.assertEqual(receipt['manifest_sha256'], publish.sha(self.manifest_path))
        self.assertEqual(receipt['pack_sha256'], self.manifest['files']['index.pck']['sha256'])
        self.assertTrue((self.candidate / 'deployment/pack-verify.log').is_file())
        self.assertEqual(self.remote['index.html'], self.previous_root)
        self.assertNotIn('native/privacy.html', self.remote)

    def test_existing_identical_objects_are_readback_verified_and_not_overwritten(self):
        for name in self.manifest['upload_names']:
            self.remote[self.manifest['files'][name]['key']] = (self.build / name).read_bytes()
        self.stage()
        self.assertFalse(self.rest_puts())
        self.assertFalse(self.calls)
        self.assertIn('no overwrite', (self.candidate / 'deployment/index.js.upload.log').read_text())
        self.assertIn('SHA-256 preflight', (self.candidate / 'deployment/index.js.verify.log').read_text())
        # Reused objects should not be fetched twice after passing full GET preflight.
        js_gets = [req for req in self.store.requests if req[1] == 'GET' and req[2].endswith('/index.js')]
        self.assertEqual(len(js_gets), 1)

    def test_shared_outfit_reused_across_releases(self):
        self.remote[self.outfit_key] = self.outfit_bytes
        self.stage()
        self.assertFalse(any(self.outfit_key in req[2] for req in self.rest_puts()))
        self.assertIn('no overwrite', (self.candidate / f'deployment/{self.outfit_name}.upload.log').read_text())
        self.assertTrue((self.candidate / f'deployment/{self.outfit_name}.verify.log').is_file())

    def test_conflicting_release_or_shared_object_rejects_all_uploads(self):
        for key, body in [
            (self.prefix + 'index.js', b'same size wrong'),
            (self.prefix + 'index.js', b'longer conflicting content'),
            (self.outfit_key, b'corrupted shared outfit'),
        ]:
            with self.subTest(key=key):
                self.remote[key] = body
                with self.assertRaisesRegex(ValueError, 'Immutable release object differs'):
                    self.stage()
                self.assertFalse(self.rest_puts())
                self.assertFalse(self.calls)
                self.remote.pop(key)

    def test_same_length_different_bytes_rejected_by_hash(self):
        self.remote[self.prefix + 'index.js'] = b'x' * self.manifest['files']['index.js']['bytes']
        with self.assertRaisesRegex(ValueError, 'Immutable release object differs'):
            self.stage()
        self.assertFalse(self.rest_puts())

    def test_conflicting_direct_pack_cannot_be_hidden_by_reassembled_uploads(self):
        self.remote[self.prefix + 'index.pck'] = b'old-direct-pack'
        with self.assertRaisesRegex(ValueError, 'Immutable release object differs'):
            self.stage()
        self.assertFalse(self.rest_puts())

    def test_preflight_network_or_authorization_failure_never_allows_upload(self):
        for status in [403, 301, 302, 307]:
            self.store.head_overrides = [status]
            with self.assertRaises(RuntimeError):
                self.stage()
            self.assertFalse(self.rest_puts())
            self.assertFalse(self.calls)

    def test_preflight_retries_transient_status_and_socket_reset(self):
        self.store.head_errors = [ConnectionResetError('reset')]
        self.store.head_overrides = [503]
        self.stage()
        self.assertTrue((self.candidate / 'deployment/verified.json').is_file())

    def test_rest_put_retries_transient_502_and_socket_reset(self):
        self.store.put_errors = [BrokenPipeError('closed')]
        self.store.put_overrides = [(502, b'bad gateway')]
        self.stage()
        self.assertTrue((self.candidate / 'deployment/verified.json').is_file())

    def test_rest_put_json_success_false_fails_closed(self):
        self.store.put_overrides = [(200, b'{"success": false, "errors": []}')]
        with self.assertRaisesRegex(RuntimeError, 'R2 REST upload rejected'):
            self.stage()
        self.assertFalse((self.candidate / 'deployment/verified.json').exists())

    def test_rest_auth_401_or_403_falls_back_cleanly_to_wrangler(self):
        self.store.put_overrides = [(403, b'{"success": false}')]
        self.stage()
        r2_puts = [cmd for cmd in self.calls if 'r2' in cmd and 'put' in cmd]
        self.assertTrue(r2_puts)
        self.assertTrue((self.candidate / 'deployment/verified.json').is_file())

    def test_get_redirect_or_partial_transfer_is_not_identical(self):
        self.remote[self.prefix + 'index.html'] = (self.build / 'index.html').read_bytes()
        self.store.get_overrides = [(302, b'')]
        with self.assertRaises(RuntimeError):
            self.stage()
        self.assertFalse(self.rest_puts())
        self.store.get_overrides = [(200, b'short')]
        with self.assertRaisesRegex(ValueError, 'Immutable release object differs'):
            self.stage()
        self.assertFalse(self.rest_puts())

    def test_partial_existing_release_reuses_only_matching_objects(self):
        self.remote[self.prefix + 'index.js'] = (self.build / 'index.js').read_bytes()
        self.stage()
        self.assertEqual(len(self.rest_puts()), len(self.manifest['upload_names']) - 1)
        self.assertFalse(any((self.prefix + 'index.js') in req[2] for req in self.rest_puts()))

    def test_historical_manifest_validate_manifest_still_accepts_release_prefixed_outfits(self):
        historical = json.loads(json.dumps(self.manifest))
        historical['files'][self.outfit_name]['key'] = self.prefix + self.outfit_name
        publish.validate_manifest(self.build, historical)

    def test_duplicate_cas_shared_outfit_key_deduplicates_upload(self):
        second_name = 'body_adelie__hat_beanie__none__none.webp'
        (self.build / second_name).write_bytes(self.outfit_bytes)
        self.manifest['files'] = prepare.artifact_inventory(
            self.build, self.prefix, shared_outfits={self.outfit_name, second_name}
        )
        self.manifest['upload_names'].append(second_name)
        self.save_manifest()
        self.stage()
        matching_puts = [req for req in self.rest_puts() if self.outfit_key in req[2]]
        self.assertEqual(len(matching_puts), 1)
        self.assertTrue((self.candidate / f'deployment/{second_name}.upload.log').is_file())
        self.assertTrue((self.candidate / f'deployment/{second_name}.verify.log').is_file())

    def test_unsafe_shared_outfit_keys_rejected(self):
        for name, key in [
            ('index.html', self.outfit_key),
            (self.outfit_name, 'shared/outfits/' + '0' * 64 + '.webp'),
            (self.outfit_name, 'shared/outfits/badname.webp'),
            (self.outfit_name, 'shared/other/' + digest(self.outfit_bytes) + '.webp'),
        ]:
            with self.subTest(name=name, key=key):
                changed = json.loads(json.dumps(self.manifest))
                changed['files'][name]['key'] = key
                with self.assertRaisesRegex(ValueError, 'Unsafe release object path'):
                    publish.validate_manifest(self.build, changed)

    def test_missing_nested_upload_rejected_before_remote_calls(self):
        self.manifest['upload_names'].remove('native/privacy.html')
        self.save_manifest()
        with self.assertRaisesRegex(ValueError, 'every artifact'):
            self.stage()
        self.assertFalse(self.store.requests)

    def test_unmanifested_nested_file_rejected_before_remote_calls(self):
        (self.build / 'native/unreviewed.html').write_text('unexpected')
        with self.assertRaisesRegex(ValueError, 'complete artifact tree'):
            self.stage()
        self.assertFalse(self.store.requests)

    def test_changed_nested_notice_rejected_before_remote_calls(self):
        (self.build / 'native/privacy.html').write_text('changed after freeze')
        with self.assertRaisesRegex(ValueError, 'Release file changed'):
            self.stage()
        self.assertFalse(self.store.requests)

    def test_path_escape_or_wrong_release_key_rejected_before_remote_calls(self):
        for name, key in [('../escape.html', self.prefix + '../escape.html'),
                          ('/absolute.html', self.prefix + '/absolute.html'),
                          ('native/privacy.html', 'native/privacy.html')]:
            with self.subTest(name=name, key=key):
                row = dict(self.manifest['files']['native/privacy.html'], key=key)
                changed = dict(self.manifest, files={name: row})
                with self.assertRaisesRegex(ValueError, 'Unsafe release object path'):
                    publish.validate_manifest(self.build, changed)
        self.assertFalse(self.store.requests)

    def test_dot_segment_build_identity_rejected(self):
        for build_id in ('.', '..'):
            with self.subTest(build_id=build_id):
                changed = dict(self.manifest, build_id=build_id, prefix=f'releases/{build_id}/')
                with self.assertRaisesRegex(ValueError, 'Invalid build identifier'):
                    publish.validate_manifest(self.build, changed)

    def test_symlinked_nested_directory_rejected(self):
        external = Path(self.temp.name) / 'external'
        shutil.move(self.build / 'native', external)
        (self.build / 'native').symlink_to(external, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'unsafe release file'):
            self.stage()
        self.assertFalse(self.store.requests)

    def test_nested_readback_mismatch_never_creates_verified_receipt(self):
        self.store.corrupt_read = self.prefix + 'native/privacy.html'
        with self.assertRaisesRegex(AssertionError, 'Remote mismatch: native/privacy.html'):
            self.stage()
        self.assertFalse((self.candidate / 'deployment/verified.json').exists())
        self.assertFalse(self.root_puts())

    def test_explicit_cached_wrangler_override_fallback_when_no_rest_auth(self):
        self.auth_value = None
        cached = Path(self.temp.name) / 'cached wrangler'
        cached.write_text('#!/bin/sh\n# synthetic executable; never invoked\n')
        cached.chmod(0o700)
        with patch.dict(publish.os.environ, {'WW_WRANGLER': str(cached)}):
            self.stage()
        r2_calls = [cmd for cmd in self.calls if 'r2' in cmd]
        self.assertTrue(r2_calls)
        self.assertTrue(all(cmd[0] == str(cached) for cmd in r2_calls))
        self.assertTrue((self.candidate / 'deployment/verified.json').exists())

    def test_invalid_wrangler_override_never_reaches_remote_calls(self):
        disabled = Path(self.temp.name) / 'nonexecutable'
        disabled.write_text('synthetic; never invoked')
        disabled.chmod(0o600)
        for path in (str(disabled), str(disabled / 'missing'), str(Path(self.temp.name)), 'relative-wrangler', ''):
            for mode in ('stage', 'promote'):
                with self.subTest(path=path, mode=mode), patch.dict(publish.os.environ, {'WW_WRANGLER': path}):
                    with self.assertRaisesRegex(ValueError, 'absolute executable file'):
                        publish.publish(self.candidate, mode, self.browser, self.gallery, digest(self.previous_root))
        self.assertFalse(self.calls)
        self.assertFalse(self.store.requests)

    def test_historical_manifest_is_readable_but_never_reclassified_for_publication(self):
        for key in (*prepare.release_channels.leaderboard_release_fields('production'), 'project_release_sha256'):
            self.manifest.pop(key)
        self.save_manifest()
        original = self.manifest_path.read_bytes()
        publish.validate_manifest(self.build, self.manifest)
        for mode in ('stage', 'promote'):
            with self.subTest(mode=mode), self.assertRaisesRegex(ValueError, 'complete explicit'):
                publish.publish(self.candidate, mode, self.browser, self.gallery, digest(self.previous_root))
        self.assertFalse(self.calls)
        self.assertFalse((self.candidate / 'deployment').exists())
        self.assertEqual(self.manifest_path.read_bytes(), original)

    def test_partial_binding_or_testing_channel_refuses_both_publication_modes(self):
        original = dict(self.manifest)
        cases = []
        for key in ('leaderboard_environment', 'leaderboard_distribution_role',
                    'leaderboard_channel_policy', 'project_release_sha256'):
            changed = dict(original)
            changed.pop(key)
            cases.append(changed)
        cases.append({**original, **prepare.release_channels.leaderboard_release_fields('staging')})
        cases.append({**original, 'leaderboard_distribution_role': 'internal_testing'})
        cases.append({**original, 'leaderboard_channel_policy': 'unrecognized'})
        for index, changed in enumerate(cases):
            self.manifest = changed
            self.save_manifest()
            for mode in ('stage', 'promote'):
                with self.subTest(case=index, mode=mode), self.assertRaises(ValueError):
                    publish.publish(self.candidate, mode, self.browser, self.gallery, digest(self.previous_root))
        self.assertFalse(self.calls)
        self.assertFalse((self.candidate / 'deployment').exists())

    def test_prepared_project_hash_and_literal_must_match_before_remote_access(self):
        original = dict(self.manifest)
        for hash_matches in (False, True):
            (self.project / 'project.godot').write_text('[leaderboard]\nenvironment="staging"\n')
            self.manifest = {**original, 'project_release_sha256': publish.sha(self.project / 'project.godot') if hash_matches else '0' * 64}
            self.save_manifest()
            for mode in ('stage', 'promote'):
                with self.subTest(hash_matches=hash_matches, mode=mode), self.assertRaises(ValueError):
                    publish.publish(self.candidate, mode, self.browser, self.gallery, digest(self.previous_root))
        self.assertFalse(self.calls)

    def test_project_channel_change_during_gallery_revalidation_blocks_root_write(self):
        self.stage()
        self.calls.clear()
        self.gallery_hook = lambda: (self.project / 'project.godot').write_text('[leaderboard]\nenvironment="staging"\n')
        with self.assertRaisesRegex(ValueError, 'Prepared production project differs'):
            self.promote()
        self.assertFalse(self.root_puts())
        self.assertEqual(self.remote['index.html'], self.previous_root)

    def test_manifest_rewrite_after_staging_cannot_promote_even_with_valid_file_hashes(self):
        self.stage()
        self.calls.clear()
        (self.build / 'native/privacy.html').write_text('replaced after staging')
        self.manifest['files'] = prepare.artifact_inventory(self.build, self.prefix, shared_outfits={self.outfit_name})
        self.save_manifest()
        with self.assertRaisesRegex(AssertionError, 'staged manifest'):
            self.promote()
        self.assertFalse(self.calls)

    def test_compare_and_swap_rejects_changed_production_and_preserves_precheck(self):
        self.stage()
        self.calls.clear()
        with self.assertRaisesRegex(AssertionError, 'Production changed since precheck'):
            self.promote('0' * 64)
        self.assertFalse(self.root_puts())
        self.assertEqual(self.remote['index.html'], self.previous_root)
        self.assertEqual((self.candidate / 'deployment/root-before-switch.html').read_bytes(), self.previous_root)

    def test_promotion_keeps_exact_rollback_and_readback(self):
        self.stage()
        self.calls.clear()
        self.promote()
        self.assertEqual(len(self.root_puts()), 1)
        self.assertEqual(self.remote['index.html'], (self.build / 'index.html').read_bytes())
        self.assertEqual((self.candidate / 'deployment/root-before-switch.html').read_bytes(), self.previous_root)
        receipt = json.loads((self.candidate / 'deployment/promoted.json').read_text())
        self.assertEqual(receipt['rollback_sha256'], digest(self.previous_root))
        self.assertEqual(receipt['root_sha256'], publish.sha(self.build / 'index.html'))
        self.assertEqual(receipt['manifest_sha256'], publish.sha(self.manifest_path))

    def test_rejected_browser_receipt_prevents_root_switch(self):
        self.stage()
        self.calls.clear()
        save_json(self.browser, {'build_id': self.manifest['build_id'], 'accepted': False})
        with self.assertRaises(AssertionError):
            self.promote()
        self.assertFalse(self.calls)

    def test_entrypoint_changed_during_gallery_revalidation_prevents_root_switch(self):
        self.stage()
        self.calls.clear()
        self.gallery_hook = lambda: (self.build / 'index.html').write_text('changed during preflight')
        with self.assertRaisesRegex(AssertionError, 'entrypoint changed before promotion'):
            self.promote()
        self.assertFalse(self.root_puts())
        self.assertEqual(self.remote['index.html'], self.previous_root)


class R2AuthResolutionTests(unittest.TestCase):
    def test_prefers_env_token_and_validates_wrangler_expiry(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cfg = root / 'wrangler.toml'
            acct = '1' * 32
            cfg.write_text(f'account_id = "{acct}"\n')
            wrangler_toml = root / 'default.toml'
            future = (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=1)).isoformat()
            past = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=5)).isoformat()
            wrangler_toml.write_text(f'oauth_token = "oauth-ok"\nexpiration_time = "{future}"\n')
            with patch.object(publish, '_wrangler_config_candidates', return_value=[wrangler_toml]):
                with patch.dict(publish.os.environ, {'CLOUDFLARE_API_TOKEN': 'env-tok'}, clear=False):
                    self.assertEqual(publish.resolve_r2_api_auth(cfg), (acct, 'env-tok', 'env'))
                with patch.dict(publish.os.environ, {}, clear=True):
                    self.assertEqual(publish.resolve_r2_api_auth(cfg), (acct, 'oauth-ok', 'wrangler_oauth'))
                wrangler_toml.write_text(f'oauth_token = "oauth-old"\nexpiration_time = "{past}"\n')
                with patch.dict(publish.os.environ, {}, clear=True):
                    self.assertIsNone(publish.resolve_r2_api_auth(cfg))


class WranglerSelectionTests(unittest.TestCase):
    def test_default_wrangler_path_is_unchanged(self):
        with patch.dict(publish.os.environ, {}, clear=True):
            self.assertEqual(publish.wrangler_executable(), publish.WRANGLER)


class CommandLogTests(unittest.TestCase):
    def test_real_command_wrapper_creates_nested_log_parent(self):
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory) / 'native/privacy.html.upload.log'
            with patch.object(publish.subprocess, 'run', return_value=subprocess.CompletedProcess([], 0, stdout=b'ok')):
                publish.run(['local-fixture-only'], log)
            self.assertEqual(log.read_bytes(), b'ok')


if __name__ == '__main__':
    unittest.main()
