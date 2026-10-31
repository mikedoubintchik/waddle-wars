"""Small preparation contract; no Godot export or browser launch."""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch
from types import SimpleNamespace

ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('qa_export',ROOT/'tools/qa/chrome_reference_export.py')
qa=importlib.util.module_from_spec(spec);spec.loader.exec_module(qa)

class ExportPreparationTest(unittest.TestCase):
    def test_production_contract_preserved_in_fresh_copy(self):
        with tempfile.TemporaryDirectory() as temp:
            source=Path(temp)/'source';source.mkdir()
            for name in ('assets','data','scenes','scripts'):
                (source/name).mkdir();(source/name/'fixture.txt').write_text('unchanged')
            (source/'tools/qa').mkdir(parents=True)
            for suffix in ('gd','js'):
                shutil.copy2(ROOT/f'tools/qa/chrome_reference_bridge.{suffix}',source/f'tools/qa/chrome_reference_bridge.{suffix}')
            for name in ('project.godot','export_presets.cfg'):shutil.copy2(ROOT/name,source/name)
            original_project=(source/'project.godot').read_bytes()
            original_preset=(source/'export_presets.cfg').read_bytes()
            old_root=qa.ROOT;qa.ROOT=source
            try:
                out=Path(temp)/'result'
                with contextlib.redirect_stdout(io.StringIO()):qa.prepare(out)
            finally:qa.ROOT=old_root
            self.assertEqual((source/'project.godot').read_bytes(),original_project)
            self.assertEqual((source/'export_presets.cfg').read_bytes(),original_preset)
            before=qa.helpers._preset_sections(original_preset.decode())
            after=qa.helpers._preset_sections((out/'project/export_presets.cfg').read_text())
            self.assertEqual(after['preset.0.options'].strip(),before['preset.4.options'].strip())
            self.assertEqual(after['preset.0'].replace(',_qa_local/*.js','').strip(),before['preset.4'].strip())
            project=(out/'project/project.godot').read_text()
            self.assertEqual(project.count('ChromeReferenceQA='),1)
            self.assertIn('ChromeReferenceQA=',project.split('[autoload]')[1].split('[qa]')[0])
            self.assertIn('run/main_scene="res://scenes/ui/main.tscn"',project)
            self.assertNotIn('force_touch',project)
            manifest=json.loads((out/'manifest.json').read_text())
            self.assertEqual(len(manifest['qa_token']),32)
            self.assertEqual(qa.inventory(out/'project'),manifest['export_input_sha256'])
            self.assertFalse((out/'build.json').exists())
            with self.assertRaises(FileExistsError):qa.prepare(out)

class ExportAudioModeTest(unittest.TestCase):
    def test_silent_is_explicit_and_preserves_standard_export(self):
        # Exercise real build HTML/receipt logic; replace only engine subprocesses
        # and the independently tested auth isolation transform.
        for silent in (False, True):
            with self.subTest(silent=silent), tempfile.TemporaryDirectory() as temp:
                root=Path(temp); out=root/'output'; project=out/'project'; web=out/'web'
                project.mkdir(parents=True); web.mkdir()
                scalar=root/'qa_shots/tests/web-memory-20261007-v6/memory_scalar_helper.js'
                scalar.parent.mkdir(parents=True); scalar.write_text('// scalar fixture')
                head='<script>/* production head */</script>'
                standard=head+'\n<script>const GODOT_CONFIG = {args: ["existing"]}; const engine = new Engine(GODOT_CONFIG);</script>'
                (out/'production-head.html').write_text(head)
                qa.write(out/'manifest.json', {'export_input_sha256':{}, 'source_fingerprint':'source', 'production_head_sha256':'head'})
                calls=[]
                def engine_stub(command, **kwargs):
                    calls.append(command)
                    if '--export-release' in command:
                        (web/'index.html').write_text(standard)
                        for name in ('index.pck','index.wasm','index.js'):
                            (web/name).write_text('fixture '+name)
                    return SimpleNamespace(returncode=0)
                with patch.object(qa,'ROOT',root), patch.object(qa.subprocess,'run',side_effect=engine_stub), patch.object(qa.offline,'install',side_effect=lambda html:(html,{'mode':'offline_visual_qa'})), contextlib.redirect_stdout(io.StringIO()):
                    qa.build(out,'unused-godot',silent=silent)
                actual=(web/'index.html').read_text()
                injection='GODOT_CONFIG.args = [...(GODOT_CONFIG.args || []), "--audio-driver", "Dummy"];'
                self.assertEqual(actual.count(injection),int(silent))
                if silent:
                    self.assertLess(actual.index(injection),actual.index('const engine = new Engine'))
                self.assertEqual((out/'standard-exported-index.html').read_text(),standard)
                self.assertIn('args: ["existing"]',actual)
                self.assertIn('"runtime_audio_driver": "'+('Dummy' if silent else 'WebAudio')+'"',actual)
                manifest=json.loads((out/'manifest.json').read_text())
                self.assertEqual('runtime_audio_override' in manifest,silent)
                build=json.loads((out/'build.json').read_text())
                self.assertEqual(build['audio'].startswith('Dummy'),silent)
                self.assertTrue(build['no_final_browser_acceptance'])
                self.assertEqual(len(calls),2)
                self.assertTrue(all(c[c.index('--audio-driver')+1]=='Dummy' for c in calls))

if __name__=='__main__':unittest.main()
