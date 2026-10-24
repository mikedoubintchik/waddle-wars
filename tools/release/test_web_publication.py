#!/usr/bin/env python3
"""Immutable Web orchestration tests; fake export/object store, no remote writes."""
from contextlib import nullcontext, redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from urllib.parse import unquote, urlparse
from unittest.mock import patch
import hashlib
import io
import json
import shutil
import subprocess
import tempfile
import unittest

import prepare_web_release as prepare
import publish_web_candidate as publish

REPO = Path(__file__).resolve().parents[2]
REAL_RUN = subprocess.run


def digest(data):
    return hashlib.sha256(data).hexdigest()


def save_json(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n')


class PreparationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / 'source'
        self.root.mkdir()
        self.out = Path(self.temp.name) / 'candidate'
        self.commands = []
        self.export_hook = None
        files = {
            'project.godot': '[application]\nconfig/name="Fixture"\n',
            'scripts/utilities/game_config.gd': 'const BUILD_ID: String = "source-build"\n',
            'web/analytics.js': 'window.fixtureAnalytics = true;',
            'web/oauth-home.html': "<html><script>var options = {build: 'homepage-analytics-v1'};</script></html>",
            'web/oauth-privacy.html': '<html>Browser disclosure</html>',
            'web/native/privacy.html': '<html>Native disclosure</html>',
            'web/native/delete-data.html': '<html>Deletion instructions</html>',
            'web/share.png': 'fixture-share',
        }
        for name, data in files.items():
            target = self.root/name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(data)
        for name in ('prepare_web_release.py', 'publish_web_candidate.py', 'web_import_profile.py',
                     'web_pack_memory.py', 'serial_import.py'):
            target = self.root/'tools/release'/name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(REPO/'tools/release'/name, target)
        target = self.root/'tools/art/release_scope.py'
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(REPO/'tools/art/release_scope.py', target)
        for name in ('sync_web_analytics.py', 'stage_web_analytics.py'):
            shutil.copyfile(REPO/'tools'/name, self.root/'tools'/name)
        sync = prepare.module('fixture_sync', self.root/'tools/sync_web_analytics.py')
        (self.root/'export_presets.cfg').write_text(sync.render('html/head_include=""\n', files['web/analytics.js']))
        self.real_module = prepare.module
        self.addCleanup(patch.stopall)
        patch.object(prepare, 'ROOT', self.root).start()
        patch.object(prepare, 'module', side_effect=self.load_module).start()
        patch.object(prepare.subprocess, 'run', side_effect=self.run_command).start()

    def load_module(self, name, path):
        if name == 'release_inventory':
            return SimpleNamespace(snapshot=lambda root: {'fingerprint': 'f'*64})
        if name == 'release_web_preset':
            return SimpleNamespace(_preset_sections=lambda text: {
                'preset.4': 'name="Web"\nscript_export_mode=2\nexclude_filter="tests/*,qa_shots/*,art_src/*"',
                'preset.4.options': 'html/head_include=""'})
        if name == 'release_import_profile':
            return SimpleNamespace(apply_to_project=lambda *args: {'fixture': True},
                                   verify_pack=lambda *args, **kwargs: {'verified_textures': 0})
        if name == 'release_pack_memory':
            return SimpleNamespace(apply=lambda path: {'fixture': True})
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
                (build/'index.html').write_text("<html><head><script>var build = 'web-unversioned';</script></head><body>game</body></html>")
                (build/'index.js').write_text('var fixtureEngine = true;')
                (build/'index.pck').write_bytes(b'fixture-packed-bytes')
                if self.export_hook:
                    self.export_hook()
            return subprocess.CompletedProcess(command, 0)
        # Actual local sync check, copy and JavaScript syntax check. Never Godot.
        return REAL_RUN(command, **kwargs)

    def prepare(self, out=None):
        with redirect_stdout(io.StringIO()):
            prepare.prepare(out or self.out, 'fixture-godot')

    def test_notices_staged_and_recursively_frozen_with_exact_build_identity(self):
        self.prepare()
        manifest = json.loads((self.out/'candidate-artifacts.json').read_text())
        source = json.loads((self.out/'candidate-source.json').read_text())
        build_id = manifest['build_id']
        self.assertEqual(source['release_identity'], manifest['release_identity'])
        self.assertEqual(source['web_static_inputs_sha256'], manifest['web_static_inputs_sha256'])
        for name in ('analytics.js', 'oauth-home.html', 'oauth-privacy.html', 'native/privacy.html', 'native/delete-data.html'):
            path = self.out/'build'/name
            self.assertEqual(manifest['files'][name]['sha256'], prepare.sha(path))
            self.assertEqual(manifest['files'][name]['key'], f'releases/{build_id}/{name}')
            self.assertIn(name, manifest['upload_names'])
            self.assertEqual(source['web_static_inputs_sha256']['web/'+name], prepare.sha(self.root/'web'/name))
        self.assertIn("build: '"+build_id+"'", (self.out/'build/oauth-home.html').read_text())
        self.assertIn("var build = '"+build_id+"'", (self.out/'build/index.html').read_text())
        self.assertNotIn('web-unversioned', (self.out/'script-0.js').read_text())
        self.assertIn('source-build', (self.root/'scripts/utilities/game_config.gd').read_text())
        self.assertIn('homepage-analytics-v1', (self.root/'web/oauth-home.html').read_text())
        self.assertEqual(self.commands[0][-1], '--check')
        self.assertNotIn('index.pck', manifest['upload_names'])
        self.assertTrue(manifest['normal_audio'])
        self.assertFalse(manifest['qa_bridge'])
        identity = digest(json.dumps({'source': source['source']['fingerprint'], 'tooling': source['tooling_sha256'],
                                     'import_sidecars': source['source_import_sidecars_sha256'],
                                     'web_static_inputs': source['web_static_inputs_sha256']}, sort_keys=True).encode())
        self.assertEqual(identity, source['release_identity'])

    def test_notice_edit_changes_identity_even_with_same_game_fingerprint(self):
        self.prepare()
        before = json.loads((self.out/'candidate-artifacts.json').read_text())
        (self.root/'web/native/privacy.html').write_text('<html>Corrected native disclosure</html>')
        second = Path(self.temp.name)/'second'
        self.prepare(second)
        after = json.loads((second/'candidate-artifacts.json').read_text())
        self.assertEqual(before['source_fingerprint'], after['source_fingerprint'])
        self.assertNotEqual(before['build_id'], after['build_id'])
        self.assertNotEqual(before['release_identity'], after['release_identity'])

    def test_stale_embedded_analytics_fails_before_copy_or_engine(self):
        (self.root/'web/analytics.js').write_text('window.changedAnalytics = true;')
        with self.assertRaises(subprocess.CalledProcessError):
            self.prepare()
        self.assertFalse(self.out.exists())
        self.assertEqual(len(self.commands), 1)

    def test_notice_change_during_export_cannot_freeze_manifest(self):
        self.export_hook = lambda: (self.root/'web/native/privacy.html').write_text('changed during export')
        with self.assertRaisesRegex(AssertionError, 'Web static inputs changed'):
            self.prepare()
        self.assertFalse((self.out/'candidate-artifacts.json').exists())

    def test_new_copied_static_asset_during_export_cannot_freeze_manifest(self):
        self.export_hook = lambda: (self.root/'web/favicon.ico').write_bytes(b'new')
        with self.assertRaisesRegex(AssertionError, 'Web static inputs changed'):
            self.prepare()
        self.assertFalse((self.out/'candidate-artifacts.json').exists())

    def test_staging_tool_change_during_export_cannot_freeze_manifest(self):
        script = self.root/'tools/stage_web_analytics.py'
        self.export_hook = lambda: script.write_text(script.read_text()+'\n# changed\n')
        with self.assertRaisesRegex(AssertionError, 'Release tooling changed'):
            self.prepare()
        self.assertFalse((self.out/'candidate-artifacts.json').exists())

    def test_recursive_inventory_refuses_symlink(self):
        build = Path(self.temp.name)/'build'
        build.mkdir()
        (build/'native').symlink_to(self.root/'web/native', target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'Symlink'):
            prepare.artifact_inventory(build, 'releases/test/')


class PublicationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.candidate = Path(self.temp.name)/'candidate'
        self.build = self.candidate/'build'
        self.build.mkdir(parents=True)
        self.prefix = 'releases/web-test-fixture/'
        pack = b'fixture-pack'
        files = {
            'index.html': b'<html><head><base href="/releases/web-test-fixture/"></head></html>',
            'index.js': b'var game = true;', 'index.pck': pack, 'index.pck.part0': pack,
            'index.pck.parts.json': json.dumps({'parts':[{'key':self.prefix+'index.pck.part0'}]}).encode(),
            'analytics.js': b'var analytics = true;', 'oauth-home.html': b'home',
            'oauth-privacy.html': b'web disclosure', 'native/privacy.html': b'native disclosure'}
        for name, data in files.items():
            path = self.build/name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        self.manifest = {'build_id':'web-test-fixture', 'prefix':self.prefix, 'source_fingerprint':'f'*64,
                         'files':prepare.artifact_inventory(self.build, self.prefix),
                         'upload_names':sorted(set(files)-{'index.pck'}), 'normal_audio':True,
                         'qa_bridge':False, 'pack_reassembly_verified':True}
        self.manifest_path = self.candidate/'candidate-artifacts.json'
        self.save_manifest()
        self.remote = {'index.html': b'<html>exact previous root</html>'}
        self.previous_root = self.remote['index.html']
        self.calls = []
        self.corrupt_read = None
        self.gallery_hook = None
        self.browser = Path(self.temp.name)/'browser.json'
        save_json(self.browser, {'build_id':self.manifest['build_id'], 'accepted':True})
        self.gallery = Path(self.temp.name)/'gallery'
        self.gallery.mkdir()
        save_json(self.gallery/'capture-request.json', {'end_fingerprint':'f'*64})
        self.addCleanup(patch.stopall)
        patch.object(publish, 'run', side_effect=self.run_command).start()

    def save_manifest(self):
        save_json(self.manifest_path, self.manifest)

    def run_command(self, command, log):
        command = [str(value) for value in command]
        self.calls.append(command)
        log.parent.mkdir(parents=True, exist_ok=True)
        log.write_text('local fake object store\n')
        if 'r2' in command:
            operation = command[command.index('object')+1]
            key = command[command.index(operation)+1].removeprefix('waddle-wars-web/')
            file = Path(command[command.index('--file')+1])
            if operation == 'put':
                self.remote[key] = file.read_bytes()
            else:
                file.write_bytes(self.remote[key])
        elif command[0] == 'curl':
            url = next(value for value in command if value.startswith('https://'))
            key = unquote(urlparse(url).path.lstrip('/'))
            target = Path(command[command.index('-o')+1])
            if key == self.prefix+'index.pck':
                spec = json.loads(self.remote[self.prefix+'index.pck.parts.json'])
                data = b''.join(self.remote[part['key']] for part in spec['parts'])
            else:
                data = self.remote[key]
            target.write_bytes(b'corrupt' if key == self.corrupt_read else data)
        elif 'delivery-delta' in command:
            if self.gallery_hook:
                self.gallery_hook()
        else:
            self.fail('Unexpected command: '+repr(command))

    def stage(self):
        with redirect_stdout(io.StringIO()):
            publish.publish(self.candidate, 'stage')

    def promote(self, expected=None):
        with redirect_stdout(io.StringIO()):
            publish.publish(self.candidate, 'promote', self.browser, self.gallery,
                            expected or digest(self.previous_root))

    def root_puts(self):
        return [call for call in self.calls if 'put' in call and 'waddle-wars-web/index.html' in call]

    def test_nested_upload_readback_and_manifest_receipt(self):
        self.stage()
        self.assertEqual(self.remote[self.prefix+'native/privacy.html'], b'native disclosure')
        log = self.candidate/'deployment/native/privacy.html.upload.log'
        self.assertTrue(log.is_file())
        self.assertTrue(log.with_name('privacy.html.verify.log').is_file())
        self.assertFalse(log.with_name('privacy.html.download').exists())
        native_put = next(call for call in self.calls if 'put' in call and 'waddle-wars-web/'+self.prefix+'native/privacy.html' in call)
        self.assertEqual(native_put[native_put.index('--content-type')+1], 'text/html')
        self.assertTrue(any('https://play.waddlewars.io/'+self.prefix+'native/privacy.html' in call for call in self.calls))
        receipt = json.loads((self.candidate/'deployment/verified.json').read_text())
        self.assertEqual(receipt['manifest_sha256'], publish.sha(self.manifest_path))
        self.assertEqual(receipt['pack_sha256'], self.manifest['files']['index.pck']['sha256'])
        self.assertEqual(self.remote['index.html'], self.previous_root)
        self.assertNotIn('native/privacy.html', self.remote)

    def test_missing_nested_upload_rejected_before_remote_calls(self):
        self.manifest['upload_names'].remove('native/privacy.html')
        self.save_manifest()
        with self.assertRaisesRegex(ValueError, 'every artifact'):
            self.stage()
        self.assertFalse(self.calls)

    def test_unmanifested_nested_file_rejected_before_remote_calls(self):
        (self.build/'native/unreviewed.html').write_text('unexpected')
        with self.assertRaisesRegex(ValueError, 'complete artifact tree'):
            self.stage()
        self.assertFalse(self.calls)

    def test_changed_nested_notice_rejected_before_remote_calls(self):
        (self.build/'native/privacy.html').write_text('changed after freeze')
        with self.assertRaisesRegex(ValueError, 'Release file changed'):
            self.stage()
        self.assertFalse(self.calls)

    def test_path_escape_or_wrong_release_key_rejected_before_remote_calls(self):
        for name, key in [('../escape.html', self.prefix+'../escape.html'),
                          ('/absolute.html', self.prefix+'/absolute.html'),
                          ('native/privacy.html', 'native/privacy.html')]:
            with self.subTest(name=name, key=key):
                row = dict(self.manifest['files']['native/privacy.html'], key=key)
                changed = dict(self.manifest, files={name:row})
                with self.assertRaisesRegex(ValueError, 'Unsafe release object path'):
                    publish.validate_manifest(self.build, changed)
        self.assertFalse(self.calls)

    def test_dot_segment_build_identity_rejected(self):
        for build_id in ('.', '..'):
            with self.subTest(build_id=build_id):
                changed = dict(self.manifest, build_id=build_id, prefix=f'releases/{build_id}/')
                with self.assertRaisesRegex(ValueError, 'Invalid build identifier'):
                    publish.validate_manifest(self.build, changed)

    def test_symlinked_nested_directory_rejected(self):
        external = Path(self.temp.name)/'external'
        shutil.move(self.build/'native', external)
        (self.build/'native').symlink_to(external, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'unsafe release file'):
            self.stage()
        self.assertFalse(self.calls)

    def test_nested_readback_mismatch_never_creates_verified_receipt(self):
        self.corrupt_read = self.prefix+'native/privacy.html'
        with self.assertRaisesRegex(AssertionError, 'Remote mismatch: native/privacy.html'):
            self.stage()
        self.assertFalse((self.candidate/'deployment/verified.json').exists())
        self.assertFalse(self.root_puts())

    def test_manifest_rewrite_after_staging_cannot_promote_even_with_valid_file_hashes(self):
        self.stage()
        self.calls.clear()
        (self.build/'native/privacy.html').write_text('replaced after staging')
        self.manifest['files'] = prepare.artifact_inventory(self.build, self.prefix)
        self.save_manifest()
        with self.assertRaisesRegex(AssertionError, 'staged manifest'):
            self.promote()
        self.assertFalse(self.calls)

    def test_compare_and_swap_rejects_changed_production_and_preserves_precheck(self):
        self.stage()
        self.calls.clear()
        with self.assertRaisesRegex(AssertionError, 'Production changed since precheck'):
            self.promote('0'*64)
        self.assertFalse(self.root_puts())
        self.assertEqual(self.remote['index.html'], self.previous_root)
        self.assertEqual((self.candidate/'deployment/root-before-switch.html').read_bytes(), self.previous_root)

    def test_promotion_keeps_exact_rollback_and_readback(self):
        self.stage()
        self.calls.clear()
        self.promote()
        self.assertEqual(len(self.root_puts()), 1)
        self.assertEqual(self.remote['index.html'], (self.build/'index.html').read_bytes())
        self.assertEqual((self.candidate/'deployment/root-before-switch.html').read_bytes(), self.previous_root)
        receipt = json.loads((self.candidate/'deployment/promoted.json').read_text())
        self.assertEqual(receipt['rollback_sha256'], digest(self.previous_root))
        self.assertEqual(receipt['root_sha256'], publish.sha(self.build/'index.html'))
        self.assertEqual(receipt['manifest_sha256'], publish.sha(self.manifest_path))

    def test_rejected_browser_receipt_prevents_root_switch(self):
        self.stage()
        self.calls.clear()
        save_json(self.browser, {'build_id':self.manifest['build_id'], 'accepted':False})
        with self.assertRaises(AssertionError):
            self.promote()
        self.assertFalse(self.calls)

    def test_entrypoint_changed_during_gallery_revalidation_prevents_root_switch(self):
        self.stage()
        self.calls.clear()
        self.gallery_hook = lambda: (self.build/'index.html').write_text('changed during preflight')
        with self.assertRaisesRegex(AssertionError, 'entrypoint changed before promotion'):
            self.promote()
        self.assertFalse(self.root_puts())
        self.assertEqual(self.remote['index.html'], self.previous_root)


class CommandLogTests(unittest.TestCase):
    def test_real_command_wrapper_creates_nested_log_parent(self):
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory)/'native/privacy.html.upload.log'
            with patch.object(publish.subprocess, 'run', return_value=subprocess.CompletedProcess([], 0, stdout=b'ok')):
                publish.run(['local-fixture-only'], log)
            self.assertEqual(log.read_bytes(), b'ok')


if __name__ == '__main__':
    unittest.main()
