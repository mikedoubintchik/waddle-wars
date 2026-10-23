"""Import-cache safety tests: temporary files only, never starts Godot."""
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('qa_export',Path(__file__).with_name('chrome_reference_export.py'))
q = importlib.util.module_from_spec(spec); spec.loader.exec_module(q)

class ImportReuseTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(); self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name); self.seed = self.home/'seed'; self.out = self.home/'new'
        self.engine = {'version':'4.7.1.stable.official.example','executable_sha256':'a'*64}
        self.asset = 'assets/fish.png'
        stem = 'fish.png-'+hashlib.md5(('res://'+self.asset).encode()).hexdigest()
        self.payload = '.godot/imported/'+stem+'.ctex'; self.md5 = '.godot/imported/'+stem+'.md5'
        sidecar = '[remap]\nimporter="texture"\n[deps]\nsource_file="res://assets/fish.png"\ndest_files=["res://'+self.payload+'"]\n[params]\ncompress/mode=1\n'
        for out in (self.seed,self.out):
            self.put(out/'project'/self.asset,b'fish source')
            self.put(out/'project'/(self.asset+'.import'),sidecar.encode())
            self.put(out/'project/scripts/ui/main_menu_premium.gd',b'old UI' if out==self.seed else b'new UI')
            self.put(out/'project/scripts/ui/runner_hud.gd',b'unchanged HUD')
            self.put(out/'project/project.godot',b'project settings')
            inputs = q.inventory(out/'project')
            q.write(out/'manifest.json',{'source_sha256':inputs, 'export_input_sha256':inputs,
                'source_fingerprint':hashlib.sha256(json.dumps(inputs,sort_keys=True).encode()).hexdigest(),
                'web_import_profile':{'profile':'same'}, 'source_preset_sha256':'same'})
        self.put(self.seed/'project'/self.payload,b'imported fish')
        self.put(self.seed/'project'/self.md5,('source_md5="'+hashlib.md5(b'fish source').hexdigest()+'"\ndest_md5="'+hashlib.md5(b'imported fish').hexdigest()+'"\n').encode())
        self.put(self.seed/'web/index.pck',b'pack')
        self.built = {'source_fingerprint':json.loads((self.seed/'manifest.json').read_text())['source_fingerprint'],
            'engine':self.engine,'serial_import':{'restored':True,'exit_code':0},
            'files':{'index.pck':{'sha256':q.sha(self.seed/'web/index.pck')}}}
        q.write(self.seed/'build.json',self.built)

    def put(self,path,data):
        path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(data)

    def fallback(self,reason):
        result = q.reuse_import_cache(self.out,self.seed,self.engine)
        self.assertEqual(result['status'],'fresh-import-fallback');self.assertIn(reason,result['reason'])
        self.assertFalse((self.out/'project/.godot/imported').exists())

    def test_reuse_only_proven_imports_and_preserve_current_runtime(self):
        self.put(self.seed/'project/.godot/global_script_class_cache.cfg',b'old scripts')
        result = q.reuse_import_cache(self.out,self.seed,self.engine)
        self.assertEqual(result['status'],'reused-verified-imports');self.assertEqual(result['asset_count'],1)
        self.assertEqual((self.out/'project/scripts/ui/main_menu_premium.gd').read_bytes(),b'new UI')
        self.assertFalse((self.out/'project/.godot/global_script_class_cache.cfg').exists())
        (self.out/'project'/self.payload).write_bytes(b'changed new cache')
        self.assertEqual((self.seed/'project'/self.payload).read_bytes(),b'imported fish')

    def test_engine_binary_change_falls_back(self):
        self.engine = {**self.engine,'executable_sha256':'b'*64};self.fallback('Engine binary/version changed')

    def test_existing_destination_cache_stops_instead_of_using_unknown_bytes(self):
        self.put(self.out/'project/.godot/imported/unknown',b'not proved')
        with self.assertRaisesRegex(ValueError,'Destination imports already exist'):
            q.reuse_import_cache(self.out,self.seed,self.engine)

    def test_unsafe_import_destination_falls_back(self):
        for out in (self.seed,self.out):
            p=out/'project'/(self.asset+'.import')
            p.write_text(p.read_text().replace(self.payload,'.godot/imported/../outside.ctex'))
        self.fallback('Unsafe import destination')

    def test_legacy_official_seed_requires_both_exact_engine_logs(self):
        del self.built['engine'];q.write(self.seed/'build.json',self.built)
        for label in ('import','export'):
            (self.seed/f'{label}.log').write_text('Godot Engine v'+self.engine['version']+' - https://godotengine.org\n')
        self.assertEqual(q.import_seed_plan(self.out,self.seed,self.engine)['asset_count'],1)
        (self.seed/'export.log').write_text('Godot Engine vold - https://godotengine.org\n')
        self.fallback('Seed engine version/commit')

    def test_changed_asset_falls_back_even_with_updated_manifest(self):
        path=self.out/'project'/self.asset;path.write_bytes(b'new fish')
        self.refresh_manifest();self.fallback('outside reviewed UI-only')

    def refresh_manifest(self):
        path=self.out/'manifest.json';m=json.loads(path.read_text());m['source_sha256']=q.inventory(self.out/'project')
        m['source_fingerprint']=hashlib.sha256(json.dumps(m['source_sha256'],sort_keys=True).encode()).hexdigest();q.write(path,m)

    def test_importer_script_change_falls_back(self):
        self.put(self.out/'project/scripts/characters/post_import.gd',b'changed importer')
        self.refresh_manifest();self.fallback('outside reviewed UI-only')

    def test_project_settings_change_falls_back(self):
        (self.out/'project/project.godot').write_text('different renderer');self.refresh_manifest()
        self.fallback('outside reviewed UI-only')

    def test_import_settings_change_falls_back(self):
        p=self.out/'project'/(self.asset+'.import');p.write_text(p.read_text()+'mipmaps/generate=true\n')
        self.fallback('Asset import settings changed')

    def test_profile_change_falls_back(self):
        p=self.out/'manifest.json';m=json.loads(p.read_text());m['web_import_profile']={'profile':'changed'};q.write(p,m)
        self.fallback('Web import profile changed')

    def test_corrupted_payload_falls_back(self):
        (self.seed/'project'/self.payload).write_bytes(b'bad cache');self.fallback('Imported payload checksum mismatch')

    def test_changed_seed_source_falls_back(self):
        (self.seed/'project'/self.asset).write_bytes(b'bad old source');self.fallback('Seed source bytes changed')

    def test_missing_import_checksum_falls_back(self):
        (self.seed/'project'/self.md5).unlink();self.fallback('Import checksum missing')

    def test_unknown_cache_payload_falls_back(self):
        self.put(self.seed/'project/.godot/imported/unknown',b'unknown');self.fallback('unknown files')

    def test_incomplete_seed_falls_back(self):
        self.built['serial_import']['restored']=False;q.write(self.seed/'build.json',self.built)
        self.fallback('Seed import did not finish')

    def test_changed_seed_pack_falls_back(self):
        (self.seed/'web/index.pck').write_bytes(b'changed');self.fallback('Seed pack identity mismatch')

    def test_import_cache_symlink_falls_back(self):
        p=self.seed/'project'/self.payload;p.unlink();p.symlink_to(self.seed/'web/index.pck')
        self.fallback('Imported payload missing')

    def test_candidate_only_export_falls_back(self):
        p=self.out/'manifest.json';m=json.loads(p.read_text());m['founder_candidate']={};q.write(p,m)
        self.fallback('Candidate-only exports')

if __name__=='__main__': unittest.main()
