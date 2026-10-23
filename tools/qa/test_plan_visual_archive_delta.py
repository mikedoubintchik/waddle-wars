import hashlib
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0,str(Path(__file__).resolve().parent))
import plan_visual_archive_delta as delta
import drive_snapshot_state as tracker
import restore_visual_archive as restore


class DeltaTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(); self.root=Path(self.temp.name)
        self.prior=self.root/'prior'; self.prior.mkdir(); self.cache=self.root/'objects'; self.cache.mkdir()
        self.site=self.root/'site'; self.site.mkdir(); self.output=self.root/'delta'; self.downloads=self.root/'downloads'; self.downloads.mkdir()
        self.old=b'preserved original image'; self.digest=hashlib.sha256(self.old).hexdigest()
        (self.cache/self.digest).write_bytes(self.old)
        self.index=self.prior/'archive-index.json'
        delta.write(self.prior/'upload-file-manifest.json',{'schema':1,'files':[{'logical_path':'gallery/old.png','sha256':self.digest,'bytes':len(self.old),'category':'original_verified'}]})
        delta.write(self.prior/'bundle-plan.json',{'schema':1,'snapshot_id':'old','bundles':[]})
        delta.write(self.index,{'schema':1,'snapshot_id':'old','status':'content_readback_verified','folder_id':'old-folder',
            'file_manifest':{'path':'upload-file-manifest.json','sha256':restore.sha256(self.prior/'upload-file-manifest.json')},
            'bundle_plan':{'path':'bundle-plan.json','sha256':restore.sha256(self.prior/'bundle-plan.json')},'bundles':[],
            'objects':{self.digest:{'sha256':self.digest,'bytes':len(self.old),'storage':'existing_drive_file','drive_id':'old-original'}},
            'limitations':['Old missing sequence remains missing.']})
        (self.site/'old-copy.png').write_bytes(self.old); (self.site/'index.html').write_text('<img src="old-copy.png">')
    def tearDown(self):self.temp.cleanup()
    def prepare(self, **kwargs):
        return delta.prepare(self.index,restore.sha256(self.index),self.cache,'new-snapshot',self.output,
                             trees=[('studio',self.site)],**kwargs)
    def verify_jobs(self):
        state=self.root/'state.json'; tracker.initialize(state,self.output/'delta-upload-plan.json','new-folder')
        plan=delta.read(self.output/'delta-upload-plan.json')
        for i,row in enumerate(plan['bundles']):
            tracker.record(state,'attempt',row['key']); tracker.record(state,'uploaded',row['key'],drive_id=f'new-id-{i}')
            tracker.record(state,'verified',row['key'],remote_sha256=row['sha256'],remote_bytes=row['bytes'],
                           parent_id='new-folder',remote_name=row['key'],remote_mime=row['mime_type'])
            if row['mime_type']=='application/zip':shutil.copyfile(row['local_path'],self.downloads/row['key'])
        return state
    def test_delta_reuses_bytes_retains_old_paths_and_restores_every_alias(self):
        receipt=self.prepare(); rows,_=restore.read_manifest(self.output/'upload-file-manifest.json')
        self.assertEqual(receipt['studio_entrypoint'],'studio/index.html')
        self.assertEqual(receipt['reused_objects'],1); self.assertNotIn(self.digest,{p.name for p in (self.output/'objects').iterdir()})
        old_row=next(row for row in delta.read(self.output/'upload-file-manifest.json')['files'] if row['logical_path']=='gallery/old.png')
        self.assertEqual(old_row['category'],'original_verified')
        tracker.normalize_plan(self.output/'delta-upload-plan.json')
        cache=self.root/'all-objects'; shutil.copytree(self.cache,cache)
        for path in (self.output/'objects').iterdir():shutil.copyfile(path,cache/path.name)
        restored=self.root/'restored'; result=restore.restore(self.output/'upload-file-manifest.json',cache,restored)
        self.assertEqual(result['logical_files'],len(rows)); self.assertEqual((restored/'gallery/old.png').read_bytes(),(restored/'studio/old-copy.png').read_bytes())
        self.assertEqual((restored/'studio/index.html').read_bytes(),(self.site/'index.html').read_bytes())
    def test_dated_studio_entrypoint_survives_finalization_with_prior_paths(self):
        entry='studio-native-ingame-20261013/index.html'
        self.prepare(files=[(entry,self.site/'index.html')],studio_entrypoint=entry)
        delta.finalize(self.output,self.verify_jobs(),self.downloads)
        final=delta.read(self.output/'archive-index.json')
        self.assertEqual(final['entrypoints']['studio'],entry)
        rows,_=restore.read_manifest(self.output/'upload-file-manifest.json')
        self.assertTrue({'gallery/old.png','studio/index.html',entry}.issubset({r['logical_path'] for r in rows}))
    def test_unsafe_missing_directory_and_non_html_entrypoints_are_rejected(self):
        for entry in ('../studio/index.html','/studio/index.html','https://example.com/index.html',
                      'studio/../index.html','studio\\index.html','studio/%2e%2e/index.html',
                      'studio/index.html?x=1','studio/index.html#x','studio','studio/old-copy.png',
                      'studio/missing.html','studio/index.html/nested.html'):
            with self.subTest(entry=entry), self.assertRaises(ValueError):
                self.prepare(studio_entrypoint=entry)
            self.assertFalse(self.output.exists())
    def test_excluded_entrypoint_is_not_accepted_as_a_file(self):
        with self.assertRaisesRegex(ValueError,'not a file in the restore manifest'):
            self.prepare(excludes=['studio/index.html'])
        self.assertFalse(self.output.exists())
    def test_finalize_rechecks_entrypoint_against_bound_manifest(self):
        self.prepare(); state=self.verify_jobs()
        path=self.output/'archive-index.pending.json'; draft=delta.read(path)
        draft['entrypoints']['studio']='studio/missing.html'; delta.write(path,draft)
        with self.assertRaisesRegex(ValueError,'not a file in the restore manifest'):
            delta.finalize(self.output,state,self.downloads)
        self.assertFalse((self.output/'archive-index.json').exists())
    def test_inherited_bundle_remains_in_full_restore_plan_but_is_not_uploaded(self):
        previous={'key':'old-archive.zip','sha256':'a'*64,'bytes':1000,'mime_type':'application/zip',
                  'members':[{'logical_path':'objects/'+self.digest,'sha256':self.digest,'bytes':len(self.old)}]}
        delta.write(self.prior/'bundle-plan.json',{'schema':1,'snapshot_id':'old','bundles':[previous]})
        index=delta.read(self.index); index['bundle_plan']['sha256']=restore.sha256(self.prior/'bundle-plan.json')
        index['bundles']=[{'key':'old-archive.zip','drive_id':'existing-bundle','sha256':'a'*64,'bytes':1000}]
        index['objects'][self.digest]={'sha256':self.digest,'bytes':len(self.old),'storage':'bundle','bundle_key':'old-archive.zip',
                                     'bundle_drive_id':'existing-bundle','member':'objects/'+self.digest}
        delta.write(self.index,index); self.prepare()
        self.assertEqual(delta.read(self.output/'bundle-plan.json')['bundles'][0],previous)
        self.assertNotIn('old-archive.zip',[row['key'] for row in delta.read(self.output/'delta-upload-plan.json')['bundles']])
        delta.finalize(self.output,self.verify_jobs(),self.downloads)
        self.assertEqual(delta.read(self.output/'archive-index.json')['objects'][self.digest]['bundle_drive_id'],'existing-bundle')
    def test_unverified_base_changed_cache_and_wrong_index_are_rejected(self):
        with self.assertRaisesRegex(ValueError,'Prior index hash'):delta.prepare(self.index,'0'*64,self.cache,'new',self.output)
        (self.cache/self.digest).write_bytes(b'bad')
        with self.assertRaisesRegex(ValueError,'hash/size mismatch'):self.prepare()
        self.assertFalse(self.output.exists())
    def test_path_collision_symlink_and_mutation_fail(self):
        with self.assertRaisesRegex(ValueError,'Duplicate logical path'):
            self.prepare(files=[('studio/index.html',self.site/'index.html')])
        self.assertFalse(self.output.exists())
        (self.site/'link').symlink_to(self.site/'index.html')
        with self.assertRaisesRegex(ValueError,'Symlink'):self.prepare()
    def test_exclusions_are_explicit_and_recorded(self):
        (self.site/'unwanted.pck').write_bytes(b'not archival source')
        receipt=self.prepare(excludes=['studio/*.pck'])
        self.assertEqual(receipt['excluded_paths'],['studio/unwanted.pck'])
        self.assertNotIn('studio/unwanted.pck',[row['logical_path'] for row in delta.read(self.output/'upload-file-manifest.json')['files']])
    def test_bundle_cap_and_deterministic_hashes(self):
        (self.site/'more.bin').write_bytes(b'x'*2000)
        prior_limit=tracker.MAX_BUNDLE_BYTES
        try:
            tracker.MAX_BUNDLE_BYTES=4000; first=self.prepare()
        finally:tracker.MAX_BUNDLE_BYTES=prior_limit
        self.assertGreaterEqual(first['new_bundles'],2)
        for row in delta.read(self.output/'bundle-plan.json')['bundles']:self.assertLessEqual(row['bytes'],4000)
        copy=self.root/'second'
        tracker.MAX_BUNDLE_BYTES=4000
        try:delta.prepare(self.index,restore.sha256(self.index),self.cache,'new-snapshot',copy,trees=[('studio',self.site)])
        finally:tracker.MAX_BUNDLE_BYTES=prior_limit
        self.assertEqual(restore.sha256(self.output/'bundle-plan.json'),restore.sha256(copy/'bundle-plan.json'))
    def test_finalize_requires_raw_readback_and_writes_immutable_index(self):
        self.prepare(); state=self.root/'state.json'; tracker.initialize(state,self.output/'delta-upload-plan.json','new-folder')
        with self.assertRaisesRegex(ValueError,'readback incomplete'):delta.finalize(self.output,state,self.downloads)
        state=self.verify_jobs(); result=delta.finalize(self.output,state,self.downloads)
        final=delta.read(self.output/'archive-index.json'); self.assertEqual(final['status'],'content_readback_verified')
        self.assertEqual(final['objects'][self.digest]['drive_id'],'old-original'); self.assertEqual(final['limitations'],['Old missing sequence remains missing.'])
        self.assertFalse(result['current_modified']); self.assertNotIn(str(self.root),(self.output/'archive-index.json').read_text())
        self.assertEqual(result,delta.finalize(self.output,state,self.downloads))
        bundle=next(self.downloads.iterdir()); bundle.write_bytes(b'corrupted readback')
        with self.assertRaisesRegex(ValueError,'Local bytes changed'):delta.finalize(self.output,state,self.downloads)

if __name__=='__main__':unittest.main()
