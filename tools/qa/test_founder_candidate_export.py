"""Candidate binding, source preservation and negative gates; no engine/browser."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

SPEC=importlib.util.spec_from_file_location('founder_export',Path(__file__).with_name('founder_candidate_export.py'))
f=importlib.util.module_from_spec(SPEC);SPEC.loader.exec_module(f)

class FounderExportTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup)
        self.root=Path(self.tmp.name)/'source';self.project=Path(self.tmp.name)/'prepared'
        for base in [self.root,self.project]:base.mkdir()
        for relative in f.REQUIRED | set(f.SCRIPTS) | {'scripts/characters/runner_penguin_post_import.gd'}:
            p=self.root/relative;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(relative.encode())
            if relative.startswith(('scripts/','assets/')):
                q=self.project/relative;q.parent.mkdir(parents=True,exist_ok=True);q.write_bytes(p.read_bytes())
        self.binding={'schema':1,'id':'founder_candidate_v1','candidate_only':True,'production_ready':False,
            'appearance_id':'founder_v1','semantic_ids':{'body':'body_founder','scarf':'scarf_founder','trail':'trail_founder'},
            'recipe_ids':{'species':'emperor','scarf':'scarf_red','trail':'trail_aurora'},
            'source_sha256':{p:f.sha(self.root/p) for p in f.REQUIRED},
            'trail':{'source':f.TRAIL,'sha256':f.sha(self.root/f.TRAIL)}}
        importer='[remap]\nimporter="scene"\nimporter_version=1\ntype="PackedScene"\nuid="uid://cache"\npath="res://.godot/cache.scn"\n[deps]\nsource_file="res://assets/art/characters/runner_penguin_v1.glb"\ndest_files=["res://.godot/cache.scn"]\n[params]\nnodes/root_scale=1.0\nimport_script/path="res://scripts/characters/runner_penguin_post_import.gd"\n_subresources={\n"nodes":{"PATH:AnimationPlayer":{"optimizer/enabled":false}}\n}\n'
        for base in [self.root,self.project]:(base/f.IMPORTER).write_text(importer)
        self.binding['source_sha256']['scripts/characters/runner_penguin_post_import.gd']=f.sha(self.root/'scripts/characters/runner_penguin_post_import.gd')
        policy=f.import_policy(self.root/f.IMPORTER)
        self.binding['import_policy']={'path':f.IMPORTER,'normalized':policy,'sha256':f.policy_digest(policy)}
        self.write_binding()
        (self.project/'project.godot').write_text('[application]\nconfig/name="waddle-chrome-reference-test"\n[autoload]\nChromeReferenceQA="*res://_qa_local/chrome_reference_bridge.gd"\n\n[qa]\nroute_token="test"\n')
        (self.project/'export_presets.cfg').write_text('include_filter="data/commerce/*.json,_qa_local/*.js"\nexclude_filter="tests/*,qa_shots/*,art_src/*"\nscript_export_mode=2\n')
    def write_binding(self): (self.root/f.BINDING).write_text(json.dumps(self.binding))
    def test_install_preserves_sources_and_runtime_and_verifies(self):
        source={str(p.relative_to(self.root)):p.read_bytes() for p in self.root.rglob('*') if p.is_file()}
        runtime={str(p.relative_to(self.project)):p.read_bytes() for p in self.project.rglob('*') if p.is_file() and p.suffix=='.gd'}
        receipt=f.install(self.root,self.project)
        self.assertTrue(f.verify_prepared(self.project,receipt));self.assertFalse(receipt['gallery_eligible'])
        self.assertEqual(source,{str(p.relative_to(self.root)):p.read_bytes() for p in self.root.rglob('*') if p.is_file()})
        for p,data in runtime.items():self.assertEqual((self.project/p).read_bytes(),data)
        self.assertEqual((self.project/'project.godot').read_text().count('FounderCandidateQA='),1)
        self.assertIn('mipmaps/generate=true',(self.project/'qa_founder/trail_founder_particle_game_v1.webp.import').read_text())
        self.assertFalse((self.project/'art_src').exists())
    def test_wrong_source_rejected_before_any_install(self):
        (self.root/'scripts/characters/penguin_visual.gd').write_text('wrong')
        with self.assertRaisesRegex(ValueError,'source changed'):f.install(self.root,self.project)
        self.assertFalse((self.project/'qa_founder').exists())
    def test_prepared_runtime_drift_rejected(self):
        (self.project/'scripts/runner/runner_player.gd').write_text('wrong')
        with self.assertRaisesRegex(ValueError,'runtime differs'):f.install(self.root,self.project)
    def test_candidate_exclusion_required(self):
        for key,value in [('candidate_only',False),('production_ready',True)]:
            with self.subTest(key=key):
                old=self.binding[key];self.binding[key]=value;self.write_binding()
                with self.assertRaisesRegex(ValueError,'candidate-only'):f.validate_source(self.root)
                self.binding[key]=old
    def test_mismatch_semantic_and_recipe_ids_rejected(self):
        self.binding['semantic_ids']['scarf']='scarf_red';self.write_binding()
        with self.assertRaisesRegex(ValueError,'semantic IDs'):f.validate_source(self.root)
    def test_unsafe_or_unbound_source_rejected(self):
        self.binding['source_sha256']['../escape']='0'*64;self.write_binding()
        with self.assertRaisesRegex(ValueError,'Unsafe'):f.validate_source(self.root)
        self.binding['source_sha256'].pop('../escape');self.binding['source_sha256'].pop(f.SCRIPTS[0]);self.write_binding()
        with self.assertRaisesRegex(ValueError,'Incomplete'):f.validate_source(self.root)
    def test_prepared_tamper_rejected(self):
        receipt=f.install(self.root,self.project)
        (self.project/'qa_founder/trail_founder_particle_game_v1.webp').write_bytes(b'changed')
        with self.assertRaisesRegex(ValueError,'file changed'):f.verify_prepared(self.project,receipt)
    def test_import_policy_tamper_rejected(self):
        receipt=f.install(self.root,self.project)
        p=self.project/'qa_founder/trail_founder_particle_game_v1.webp.import';p.write_text(p.read_text().replace('mipmaps/generate=true','mipmaps/generate=false'))
        with self.assertRaisesRegex(ValueError,'import policy'):f.verify_prepared(self.project,receipt)
    def test_incomplete_prepared_file_binding_rejected(self):
        receipt=f.install(self.root,self.project);receipt['files'].pop(f.SCRIPTS[1])
        with self.assertRaisesRegex(ValueError,'Incomplete'):f.verify_prepared(self.project,receipt)
    def test_effective_model_import_policy_changes_rejected(self):
        p=self.root/f.IMPORTER;old=p.read_text()
        for before,after in [('nodes/root_scale=1.0','nodes/root_scale=2.0'),('"optimizer/enabled":false','"optimizer/enabled":true'),('runner_penguin_post_import.gd','other.gd')]:
            with self.subTest(setting=before):
                p.write_text(old.replace(before,after))
                with self.assertRaisesRegex(ValueError,'effective importer'):f.validate_source(self.root)
        p.write_text(old)
        receipt=f.install(self.root,self.project)
        q=self.project/f.IMPORTER;q.write_text(q.read_text().replace('nodes/root_scale=1.0','nodes/root_scale=2.0'))
        with self.assertRaisesRegex(ValueError,'effective importer'):f.verify_prepared(self.project,receipt)
    def test_generated_import_cache_identity_does_not_invalidate_policy(self):
        p=self.project/f.IMPORTER;p.write_text(p.read_text().replace('uid://cache','uid://new').replace('.godot/cache.scn','.godot/new.scn'))
        receipt=f.install(self.root,self.project)
        self.assertTrue(f.verify_prepared(self.project,receipt))
    def test_gate_and_duplicate_install_rejected(self):
        original=(self.project/'project.godot').read_text()
        (self.project/'project.godot').write_text('[autoload]\n')
        with self.assertRaisesRegex(ValueError,'isolated'):f.install(self.root,self.project)
        (self.project/'project.godot').write_text(original);f.install(self.root,self.project)
        with self.assertRaisesRegex(ValueError,'already installed'):f.install(self.root,self.project)
    def test_mutated_manifest_flags_rejected(self):
        receipt=f.install(self.root,self.project);receipt['gallery_eligible']=True
        with self.assertRaisesRegex(ValueError,'exclusion'):f.verify_prepared(self.project,receipt)

if __name__=='__main__':unittest.main()
