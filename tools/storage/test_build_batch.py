"""Destructive-boundary and real wrapper/CLI tests; temporary fixtures only."""
import contextlib
import copy
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import build_batch as batch


class BatchTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='ww-retention-test-')
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name).resolve()
        subprocess.run(['git', 'init', '-q', str(self.base)], check=True)
        self.build = self.base / 'build'; self.build.mkdir()
        self.old = self.build / 'old'; self.old.mkdir()
        self.kept = self.base / 'retained'; self.kept.mkdir()
        for root in (self.old, self.kept):
            (root / 'output.pck').write_bytes(b'unique fixture output\x00\x01')
            (root / 'recipe.json').write_text('{"recreation":"synthetic fixture"}\n')
        for name in ('source', 'warm', 'shared', 'receipts'):
            (self.base / name).mkdir()
        (self.build/'current').mkdir(); (self.build/'fallback').mkdir()
        self.plan = {'schema': 1, 'batch_id': 'fixture-2', 'platform': 'qa',
                     'recipe': 'Synthetic fixtures only; no engine or signing.',
                     'owned_outputs': [str(self.build/'current')],
                     'current': [str(self.build/'current')], 'fallback': [str(self.build/'fallback')],
                     'warm_cache': str(self.base/'warm'), 'shared_restore': str(self.base/'shared'),
                     'source_roots': [str(self.base)], 'managed_roots': [str(self.build)],
                     'dependency_roots': [str(self.base/'source')], 'live_reference_files': [],
                     'retire': [{'root': str(self.old), 'proof': 'local_duplicate', 'retained_root': str(self.kept)}],
                     'receipt': str(self.base/'receipts/cleanup.json')}
        self.state = self.base / 'state'

    def sealed(self):
        plan = batch.seal(self.plan)
        path = self.base/'sealed.json'
        batch.write(path, plan)
        return path, plan

    def invoke(self, path, command=None, resume=False):
        with patch.object(batch, 'STATE_ROOT', self.state), patch.object(batch, 'activity'), contextlib.redirect_stdout(io.StringIO()):
            return batch.run(path, command or [sys.executable, '-c', 'pass'], self.state, resume)

    def native_plan(self):
        self.native = self.base / 'native'
        self.native.mkdir()
        self.generation = self.native / 'ios-release123-production-b54'
        self.generation.mkdir()
        self.artifact = self.generation / 'Waddle.ipa'
        self.artifact.write_bytes(b'compiled device app')
        self.native_receipt = self.base/'receipts/native.json'
        self.authorization = self.base/'consent.json'
        batch.write(self.authorization, {'kind':'owner_named_native_retirement','authorization':'delete builds 54 and 55',
                    'platforms':['ios', 'android'],'build_numbers':[54,55]})
        self.native_input = self.base/'retire.json'
        data = {'schema':1, 'platform':'ios','dependency_roots':[str(self.base/'source')], 'live_reference_files':[],
                'receipt':str(self.native_receipt),'generations':[{'build':54,'disposition':'owner_named',
                'evidence':str(self.authorization),'roots':[str(self.generation)]}]}
        batch.write(self.native_input, data)
        self.enterContext(patch.object(batch, 'STATE_ROOT', self.state))
        self.enterContext(patch.object(batch, 'NATIVE_OUTPUTS', self.native))
        self.enterContext(patch.object(batch, 'activity'))
        return data

    def test_native_store_release_removes_exact_generation_once(self):
        data = self.native_plan()
        data['generations'][0]['disposition'] = 'released'
        batch.write(self.authorization, {'platform':'ios','build':54,'store_state':'READY_FOR_SALE','public_release_verified':True})
        batch.write(self.native_input, data)
        other = self.native/'ios-production-b56'
        other.mkdir()
        (self.generation/'outside-link').symlink_to(other, target_is_directory=True)
        batch.write(self.state/'state.json', {'tracked_outputs':[{'path':str(self.generation),'platform':'ios'},
                                                                {'path':str(other),'platform':'ios'}]})
        self.assertEqual(batch.retire_native(self.native_input), 0)
        self.assertEqual(batch.retire_native(self.native_input), 0)
        self.assertFalse(self.generation.exists())
        self.assertTrue(other.exists())
        self.assertEqual([str(other)],[e['path'] for e in batch.read(self.state/'state.json')['tracked_outputs']])
        self.generation.mkdir()
        with self.assertRaises(ValueError):
            batch.retire_native(self.native_input)

    def test_named_native_retirement_refuses_wrong_generation_or_credentials(self):
        data = self.native_plan()
        for root in (self.base, self.native, self.native/'ios-production-b540', self.native/'android-production-b54'):
            data['generations'][0]['roots'] = [str(root)]
            batch.write(self.native_input,data)
            with self.assertRaises(ValueError):
                batch.retire_native(self.native_input)
        data['generations'][0]['roots'] = [str(self.generation)]
        batch.write(self.native_input, data)
        (self.generation/'signer.p12').write_bytes(b'placeholder')
        with self.assertRaisesRegex(ValueError,'credential'):
            batch.retire_native(self.native_input)
        self.assertTrue(self.artifact.exists())
        self.assertFalse(self.native_receipt.exists())

    def test_native_retirement_recovers_interrupted_deletion(self):
        self.native_plan()
        with patch.object(batch.shutil, 'rmtree', side_effect=OSError('simulated interruption')):
            with self.assertRaises(OSError):
                batch.retire_native(self.native_input)
        self.assertIn('native_retirement', batch.read(self.state/'state.json'))
        self.assertFalse(self.generation.exists())
        self.assertFalse(self.native_receipt.exists())
        self.assertEqual(batch.retire_native(self.native_input), 0)
        self.assertFalse(any(self.native.iterdir()))
        self.assertNotIn('native_retirement', batch.read(self.state/'state.json'))

    def test_success_runs_cleanup_moves_small_records_keeps_sources_and_signed_output(self):
        (self.build/'current/current.apk').write_bytes(b'signed fixture; never delete')
        path, plan = self.sealed()
        self.assertEqual(self.invoke(path), 0)
        self.assertFalse(self.old.exists())
        self.assertTrue((self.kept/'output.pck').exists())
        self.assertTrue((self.build/'current/current.apk').exists())
        receipt = batch.read(plan['receipt'])
        self.assertEqual(receipt['status'], 'cleanup_complete')
        moved = [x for x in receipt['operations'] if x.get('moved_to')]
        self.assertEqual(len(moved), 1)
        self.assertEqual(Path(moved[0]['moved_to']).read_bytes(), (self.kept/'recipe.json').read_bytes())
        self.assertEqual(receipt['actual_available_change_bytes'], receipt['available_bytes_after']-receipt['available_bytes_before'])

    def test_released_build_fallback_is_optional(self):
        self.plan['platform'] = 'web'
        self.plan['fallback'] = []
        path, plan = self.sealed()
        self.assertEqual(self.invoke(path), 0)
        self.assertEqual(batch.read(plan['receipt'])['fallback'], [])
        self.assertFalse(self.old.exists())

    def test_worker_only_batch_does_not_require_deferring_registered_game_build(self):
        worker_output = str(self.build / 'web-worker')
        self.plan.update(platform='web-worker', current=[worker_output], owned_outputs=[worker_output],
                         fallback=[], retire=[])
        game_build = {'platform': 'web', 'path': str(self.old)}
        batch.write(self.state/'state.json', {'status': 'complete', 'tracked_outputs': [game_build]})
        path, plan = self.sealed()
        command = [sys.executable, '-c', 'from pathlib import Path; import sys; Path(sys.argv[1]).mkdir()', worker_output]
        self.assertEqual(self.invoke(path, command), 0)
        self.assertIn(game_build, batch.read(self.state/'state.json')['tracked_outputs'])
        self.assertTrue(self.old.is_dir())
        self.assertEqual(batch.read(plan['receipt'])['status'], 'cleanup_complete')

    def test_worker_only_batch_cannot_claim_or_retire_game_output(self):
        self.plan.update(platform='web-worker', fallback=[], retire=[])
        with self.assertRaisesRegex(ValueError, 'Worker-only batches'):
            self.sealed()
        worker_output = str(self.build / 'web-worker')
        self.plan.update(current=[worker_output], owned_outputs=[worker_output],
                         retire=[{'root': str(self.old), 'proof': 'local_duplicate', 'retained_root': str(self.kept)}])
        with self.assertRaisesRegex(ValueError, 'Worker-only batches'):
            self.sealed()

    def authorize_deferral(self):
        self.plan['retire'] = []
        proof = self.base/'authorization.json'
        batch.write(proof, {'schema': 1, 'kind': 'owner_authorized_retention_deferral',
            'authorization': 'Owner explicitly approved keeping old fixture for this replacement',
            'minimum_reserves_and_all_release_gates_unchanged': True,
            'batches': {self.plan['batch_id']: {'platform': self.plan['platform'],
                'current': self.plan['current'][0], 'roots': [str(self.old)]}}})
        self.plan['deferred_retirement'] = [{'root': str(self.old), 'reason': 'One replacement only',
            'authorization': str(proof), 'authorization_sha256': batch.sha(proof)}]
        batch.write(self.state/'state.json', {'status': 'complete',
            'tracked_outputs': [{'platform': self.plan['platform'], 'path': str(self.old)}]})
        return proof

    def test_owner_deferral_preserves_whole_folder_and_tracks_it_for_next_batch(self):
        self.authorize_deferral()
        (self.old/'signed.aab').write_bytes(b'signed fixture')
        before = {p.name:p.read_bytes() for p in self.old.iterdir()}
        path, plan = self.sealed()
        self.assertEqual(self.invoke(path), 0)
        self.assertEqual(before, {p.name:p.read_bytes() for p in self.old.iterdir()})
        state = batch.read(self.state/'state.json')
        self.assertTrue(any(x['path'] == str(self.old) for x in state['tracked_outputs']))
        self.assertEqual(batch.read(plan['receipt'])['deferred_retirement'], plan['deferred_retirement'])
        self.plan.pop('deferred_retirement')
        self.plan['batch_id'] = 'next-fixture'
        self.plan['receipt'] = str(self.base/'receipts/next.json')
        path, _ = self.sealed()
        with self.assertRaisesRegex(ValueError, 'Superseded output omitted'): self.invoke(path)

    def test_deferral_requires_unchanged_explicit_authorization(self):
        proof = self.authorize_deferral()
        path, plan = self.sealed()
        proof.write_text('{}')
        with self.assertRaisesRegex(ValueError, 'authorization missing or changed'): self.invoke(path)
        self.plan['deferred_retirement'][0]['authorization_sha256'] = batch.sha(proof)
        with self.assertRaisesRegex(ValueError, 'Explicit owner'): batch.seal(self.plan)
        proof.unlink()
        with self.assertRaisesRegex(ValueError, 'Required path missing'): batch.seal(self.plan)

    def test_deferral_cannot_be_reused_for_other_batch_or_overlap_retirement(self):
        self.authorize_deferral()
        self.plan['batch_id'] = 'unauthorized-next'
        with self.assertRaisesRegex(ValueError, 'outside authorized batch scope'): batch.seal(self.plan)
        self.plan['batch_id'] = 'fixture-2'
        self.plan['retire'] = [{'root': str(self.old), 'proof': 'local_duplicate', 'retained_root': str(self.kept)}]
        with self.assertRaisesRegex(ValueError, 'overlaps retirement'): batch.seal(self.plan)

    def test_deferral_cannot_hide_unregistered_output(self):
        self.authorize_deferral()
        batch.write(self.state/'state.json', {'status': 'complete', 'tracked_outputs': []})
        path, _ = self.sealed()
        with self.assertRaisesRegex(ValueError, 'already registered'): self.invoke(path)

    def test_deferral_keeps_android_reserve_enforced(self):
        self.plan['platform'] = 'android'
        self.authorize_deferral()
        path, _ = self.sealed()
        with patch.object(batch, 'free', return_value=1024), self.assertRaisesRegex(ValueError, 'Build reserve unavailable'):
            self.invoke(path)
        self.assertTrue(self.old.exists())

    def test_missing_duplicate_never_seals(self):
        (self.kept/'output.pck').unlink()
        with self.assertRaises(ValueError): batch.seal(self.plan)
        self.assertTrue(self.old.exists())

    def test_nonidentical_duplicate_never_seals(self):
        (self.kept/'output.pck').write_bytes(b'different')
        with self.assertRaises(ValueError): batch.seal(self.plan)

    def test_new_unknown_file_blocks_before_command_or_deletion(self):
        path, _ = self.sealed()
        (self.old/'new.png').write_bytes(b'new original')
        real_run = subprocess.run
        with patch.object(batch.subprocess, 'run', wraps=real_run) as run, self.assertRaisesRegex(ValueError, 'changed/new file'): self.invoke(path)
        self.assertTrue(all(call.args[0][0] == 'git' for call in run.call_args_list))
        self.assertTrue((self.old/'output.pck').exists())

    def test_changed_retained_file_blocks_cleanup(self):
        _, plan = self.sealed()
        (self.kept/'output.pck').write_bytes(b'changed')
        with self.assertRaises(ValueError): batch.check(plan)

    def test_signed_artifacts_and_source_history_never_eligible(self):
        for name in ('signed.aab', 'signed.apk', 'Signed.app', 'Release.xcarchive', 'Debug.dSYM', '.git', 'upload.p12', 'userdata.img'):
            with self.subTest(name=name):
                p=self.old/name; p.write_bytes(b'protected')
                with self.assertRaises(ValueError): batch.seal(self.plan)
                p.unlink()

    def test_active_current_fallback_or_warm_overlap_refused(self):
        for field in ('current', 'fallback', 'warm_cache', 'shared_restore'):
            plan=copy.deepcopy(self.plan)
            plan[field]=[str(self.old)] if field in ('current','fallback') else str(self.old)
            with self.subTest(field=field), self.assertRaises(ValueError): batch.seal(plan)

    def test_source_checkout_cannot_be_retired(self):
        self.plan['source_roots']=[str(self.old)]
        with self.assertRaises(ValueError): batch.seal(self.plan)

    def test_symlink_never_followed(self):
        (self.old/'source-link').symlink_to(self.base/'source', target_is_directory=True)
        with self.assertRaises(ValueError): batch.seal(self.plan)

    def test_failed_build_keeps_outputs_and_blocks_next_batch(self):
        path, _ = self.sealed()
        self.assertEqual(self.invoke(path, [sys.executable, '-c', 'raise SystemExit(7)']), 7)
        self.assertTrue((self.old/'output.pck').exists())
        with self.assertRaisesRegex(ValueError, 'Previous batch cleanup'): self.invoke(path)
        self.assertEqual(self.invoke(path, resume=True), 0)
        self.assertTrue(self.old.exists())
        self.assertEqual(batch.read(self.state/'state.json')['status'], 'failed_outputs_preserved')

    def test_cleanup_failure_blocks_next_batch_and_resume_finishes(self):
        path, _ = self.sealed()
        with patch.object(batch, 'cleanup', side_effect=ValueError('active consumer')):
            with self.assertRaisesRegex(ValueError, 'active consumer'): self.invoke(path)
        with self.assertRaisesRegex(ValueError, 'Previous batch'): self.invoke(path)
        self.assertEqual(self.invoke(path, resume=True), 0)

    def test_partial_unlink_interruption_resumes_without_rehashing_or_backup(self):
        path, _ = self.sealed()
        original = Path.unlink
        deleted = []
        def interrupt(p, *a, **kw):
            result=original(p,*a,**kw)
            if p == self.old/'output.pck':
                deleted.append(str(p)); raise OSError('synthetic interruption after unlink')
            return result
        with patch.object(Path, 'unlink', interrupt):
            with self.assertRaisesRegex(OSError, 'synthetic interruption'): self.invoke(path)
        self.assertEqual(len(deleted), 1)
        self.assertEqual(self.invoke(path, resume=True), 0)
        self.assertFalse(self.old.exists())

    def test_missing_current_stops_retirement(self):
        path, _ = self.sealed()
        (self.build/'current').rmdir()
        with self.assertRaisesRegex(ValueError, 'Current output missing'): self.invoke(path)
        self.assertTrue(self.old.exists())

    def test_unfinished_state_blocks_another_platform_too(self):
        path, _ = self.sealed()
        batch.write(self.state/'state.json', {'status': 'building'})
        with self.assertRaisesRegex(ValueError, 'Previous batch'): self.invoke(path)

    def test_single_global_lock_blocks_concurrent_batch(self):
        self.state.mkdir()
        with (self.state/'batch.lock').open('a') as lock:
            batch.fcntl.flock(lock, batch.fcntl.LOCK_EX|batch.fcntl.LOCK_NB)
            path, _ = self.sealed()
            with self.assertRaises(BlockingIOError): self.invoke(path)

    def test_forged_or_stale_lease_refused(self):
        with patch.dict(os.environ, {}, clear=True), self.assertRaises(ValueError): batch.require_lease()
        path=self.state/'state.json'
        batch.write(path, {'status':'building','pid':os.getpid(),'token':'x'})
        with patch.dict(os.environ, WADDLE_BUILD_LEASE=str(path), WADDLE_BUILD_TOKEN='x'), self.assertRaises(ValueError):
            batch.require_lease()  # No wrapper lock held.

    def test_real_child_inherits_live_lease_and_cleanup_happens_after_child(self):
        path, _ = self.sealed()
        module=Path(batch.__file__).resolve()
        command=[sys.executable, '-c', f"import runpy; m=runpy.run_path({str(module)!r});m['require_lease'].__globals__['STATE_ROOT']=__import__('pathlib').Path({str(self.state)!r});m['require_lease']();from pathlib import Path; assert Path({str(self.old/'output.pck')!r}).exists()"]
        self.assertEqual(self.invoke(path, command), 0)
        self.assertFalse(self.old.exists())

    def test_unmanaged_path_never_eligible(self):
        self.plan['managed_roots']=[str(self.base)]
        with self.assertRaises(ValueError): batch.seal(self.plan)

    def test_previous_output_cannot_be_silently_forgotten(self):
        path, _ = self.sealed()
        batch.write(self.state/'state.json', {'status':'complete','tracked_outputs':[{'platform':'qa','path':str(self.kept)}]})
        with self.assertRaisesRegex(ValueError, 'Superseded output omitted'): self.invoke(path)

    def test_current_cannot_be_an_umbrella_over_multiple_owned_generations(self):
        self.plan['current'] = [str(self.build/'family')]
        self.plan['owned_outputs'] = [str(self.build/'family/old'), str(self.build/'family/new')]
        with self.assertRaisesRegex(ValueError, 'exact generation'):
            batch.seal(self.plan)

    def test_current_must_be_exact_owned_generation_even_with_one_child(self):
        self.plan['owned_outputs'] = [str(self.build/'current/new-generation')]
        with self.assertRaisesRegex(ValueError, 'exact generation'):
            batch.seal(self.plan)

    def test_parent_current_cannot_swallow_registered_old_generation(self):
        nested = self.build/'current/old-generation'; nested.mkdir()
        (nested/'unique.png').write_bytes(b'unarchived evidence')
        path, _ = self.sealed()
        batch.write(self.state/'state.json', {'status':'complete','tracked_outputs':[
            {'platform':'qa','path':str(nested)}]})
        marker = self.base/'child-ran'
        with self.assertRaisesRegex(ValueError, 'Superseded output omitted'):
            self.invoke(path, [sys.executable, '-c', f'from pathlib import Path; Path({str(marker)!r}).touch()'])
        self.assertFalse(marker.exists())
        self.assertTrue((nested/'unique.png').exists())

    def test_parent_fallback_cannot_swallow_registered_old_generation(self):
        nested = self.build/'fallback/old-generation'; nested.mkdir()
        path, _ = self.sealed()
        batch.write(self.state/'state.json', {'status':'complete','tracked_outputs':[
            {'platform':'qa','path':str(nested)}]})
        with self.assertRaisesRegex(ValueError, 'Superseded output omitted'):
            self.invoke(path)

    def test_same_generation_cannot_expand_owned_destinations(self):
        path, _ = self.sealed()
        self.assertEqual(self.invoke(path), 0)
        self.plan['retire'] = []
        self.plan['receipt'] = str(self.base/'receipts/next.json')
        self.plan['owned_outputs'].append(str(self.build/'current/new-generation'))
        next_path = self.base/'next.json'; batch.write(next_path, batch.seal(self.plan))
        with self.assertRaisesRegex(ValueError, 'generation ownership'):
            self.invoke(next_path)

    def test_same_generation_phases_preserve_original_ownership(self):
        self.plan['owned_outputs'].append(str(self.build/'current/export'))
        path, _ = self.sealed(); self.assertEqual(self.invoke(path), 0)
        self.plan['retire'] = []
        self.plan['receipt'] = str(self.base/'receipts/phase2.json')
        self.plan['owned_outputs'] = [str(self.build/'current')]
        path = self.base/'phase2.json'; batch.write(path, batch.seal(self.plan))
        self.assertEqual(self.invoke(path), 0)
        current = next(x for x in batch.read(self.state/'state.json')['tracked_outputs']
                       if x['path'] == str(self.build/'current'))
        self.assertIn(str(self.build/'current/export'), current['owned_outputs'])

    def test_legacy_parent_cannot_be_relabelled_as_owned_output(self):
        previous = self.base/'legacy.json'
        legacy = copy.deepcopy(self.plan)
        legacy['owned_outputs'] = [str(self.build/'current/older'), str(self.build/'current/newer')]
        batch.write(previous, legacy)
        batch.write(self.state/'state.json', {'status':'complete','plan':str(previous),
            'plan_sha256':batch.sha(previous), 'tracked_outputs':[
                {'platform':'qa','path':str(self.build/'current')}]})
        path, _ = self.sealed()
        with self.assertRaisesRegex(ValueError, 'generation ownership'):
            self.invoke(path)

    def test_new_successor_must_dispose_old_fallback_and_preserves_generation_record(self):
        path, _ = self.sealed(); self.assertEqual(self.invoke(path), 0)
        successor = self.build/'successor'; successor.mkdir()
        old_fallback = self.build/'fallback'
        self.plan.update(current=[str(successor)], owned_outputs=[str(successor)],
                         fallback=[str(self.build/'current')], retire=[],
                         receipt=str(self.base/'receipts/successor.json'))
        path = self.base/'successor.json'; batch.write(path, batch.seal(self.plan))
        with self.assertRaisesRegex(ValueError, 'Superseded output omitted'):
            self.invoke(path)
        self.plan['retire'] = [{'root':str(old_fallback),'proof':'local_duplicate',
                                'retained_root':str(self.kept)}]
        batch.write(path, batch.seal(self.plan)); self.assertEqual(self.invoke(path), 0)
        self.assertFalse(old_fallback.exists())
        rows = batch.read(self.state/'state.json')['tracked_outputs']
        self.assertEqual({x['path'] for x in rows}, {str(successor), str(self.build/'current')})
        self.assertTrue(all(x.get('owned_outputs') for x in rows))

    def test_live_dependency_and_release_reference_stop_cleanup(self):
        _, plan = self.sealed()
        link=self.base/'source/consumer';link.symlink_to(self.old/'output.pck')
        ok=subprocess.CompletedProcess([],0,'')
        with patch.object(batch.subprocess,'run',return_value=ok), patch.object(batch.subprocess,'check_output',return_value=''):
            with self.assertRaisesRegex(ValueError,'Live linked consumer'): batch.activity(plan,[self.old])
            link.unlink()
            reference=self.base/'source/CURRENT';reference.write_text(str(self.old))
            plan['live_reference_files']=[str(reference)]
            with self.assertRaisesRegex(ValueError,'Live release reference'): batch.activity(plan,[self.old])

    def test_unverified_drive_index_never_authorizes_deletion(self):
        self.plan['retire'][0]={'root':str(self.old),'proof':'drive_archive','index':str(self.base/'unverified.json')}
        with self.assertRaises((ValueError,KeyError)): batch.seal(self.plan)
        self.assertTrue(self.old.exists())

    def test_direct_real_build_cli_requires_wrapper_even_isolated_python(self):
        root=Path(batch.__file__).resolve().parents[2]
        for cmd in ([sys.executable,str(root/'tools/release/build_native.py'),str(self.base/'do-not-create')],
                    [sys.executable,'-I',str(root/'tools/release/android_upload_signing.py'),'build',str(self.base/'do-not-create')],
                    [sys.executable,str(root/'tools/release/native_release.py'),'prepare','android',str(self.base/'do-not-create')]):
            result=subprocess.run(cmd,text=True,capture_output=True)
            self.assertEqual(result.returncode,2,result.stderr)
            self.assertIn('cleanup cannot be skipped',result.stderr)
            self.assertFalse((self.base/'do-not-create').exists())

    def test_signed_directory_itself_cannot_be_retirement_root(self):
        signed=self.build/'Release.xcarchive'; self.old.rename(signed)
        self.plan['retire'][0]['root']=str(signed)
        with self.assertRaisesRegex(ValueError,'Protected'): batch.seal(self.plan)

    def test_nested_source_build_cannot_be_declared_managed(self):
        nested=self.base/'source/scripts/build';nested.mkdir(parents=True)
        self.plan['managed_roots']=[str(nested)]
        with self.assertRaisesRegex(ValueError,'exact checkout'): batch.seal(self.plan)

    def test_failed_prepare_without_current_can_reconcile_without_deletion(self):
        path,_=self.sealed(); (self.build/'current').rmdir()
        self.assertEqual(self.invoke(path,[sys.executable,'-c','raise SystemExit(9)']),9)
        self.assertEqual(self.invoke(path,resume=True),0)
        self.assertTrue(self.old.exists())
        self.assertEqual(batch.read(self.plan['receipt'])['status'],'build_failed_outputs_preserved')

    def test_lease_rejects_unlisted_destination(self):
        path,_=self.sealed()
        module=Path(batch.__file__).resolve()
        command=[sys.executable,'-c',f"import runpy; m=runpy.run_path({str(module)!r});m['require_lease'].__globals__['STATE_ROOT']=__import__('pathlib').Path({str(self.state)!r});m['require_lease']({str(self.build/'unlisted')!r})"]
        self.assertNotEqual(self.invoke(path,command),0)
        self.assertTrue(self.old.exists())

    def test_sealed_plan_must_survive_retirement(self):
        plan=batch.seal(self.plan);path=self.old/'sealed.json';batch.write(path,plan)
        with self.assertRaisesRegex(ValueError,'survive retirement'): self.invoke(path)

    def test_unchanged_duplicate_execution_never_rehashes_payload(self):
        path,plan=self.sealed()
        with patch.object(batch,'sha',side_effect=AssertionError('No payload rehash on fast path')):
            batch.check(plan)

    def test_archive_gate_and_current_allow_whole_folder_retirement(self):
        index=self.base/'index.json'
        batch.write(index, {'status':'content_readback_verified','objects':{batch.sha(p):{'bytes':p.stat().st_size} for p in self.old.iterdir()}})
        current=self.base/'CURRENT';current.write_text(batch.sha(index))
        gate=self.base/'gate.json';batch.write(gate,{'status':'complete','archive_index':{'sha256':batch.sha(index)},'full_restore':{'status':'restored_and_hash_verified'},'CURRENT':{'sha256':batch.sha(current)}})
        provider=self.base/'provider.json';batch.write(provider,{'status':'unchanged_provider_identity_verified','index_sha256':batch.sha(index),'current_sha256':batch.sha(current),'checked_utc':batch.now()})
        self.plan['retire'][0]={'root':str(self.old),'proof':'drive_archive','index':str(index),'current_readback':str(current),'gate_receipt':str(gate),'provider_check':str(provider)}
        path,_=self.sealed()
        self.assertEqual(self.invoke(path),0)
        self.assertFalse(self.old.exists())

    def test_gradle_cache_inside_fallback_can_be_recreated_without_old_state_backup(self):
        candidate=self.build/'fallback'
        config=candidate/'project/android/build'
        (config/'gradle/wrapper').mkdir(parents=True)
        for name in ('build.gradle','settings.gradle','gradle/wrapper/gradle-wrapper.properties','gradle/wrapper/gradle-wrapper.jar'):
            (config/name).write_bytes(b'pinned synthetic Gradle fixture')
        batch.write(candidate/'receipt.json',{'state':'android_upload_artifact_verified_offline'})
        cache=candidate/'gradle-user/caches';cache.mkdir(parents=True)
        (cache/'regenerable.bin').write_bytes(b'recreatable fixture')
        self.plan['retire']=[{'root':str(cache),'proof':'gradle_cache','candidate':str(candidate)}]
        path,_=self.sealed()
        self.assertEqual(self.invoke(path),0)
        self.assertFalse(cache.exists())
        self.assertTrue((candidate/'receipt.json').exists())

    def test_release_exemption_cannot_keep_whole_stale_batch(self):
        artifact=self.kept/'signed.aab';artifact.write_bytes(b'signed fixture')
        self.plan['retained_releases']=[{'batch':str(self.kept),'artifact':str(artifact),'reason':'canonical signed release'}]
        path,_=self.sealed()
        batch.write(self.state/'state.json',{'status':'complete','tracked_outputs':[{'platform':'qa','path':str(self.kept)}]})
        with self.assertRaisesRegex(ValueError,'undisposed source/cache'): self.invoke(path)

    def test_multiple_signed_artifacts_in_one_batch_are_retained_together(self):
        release=self.build/'historical';release.mkdir()
        archive=release/'signed.xcarchive';archive.mkdir()
        (archive/'binary').write_bytes(b'archive fixture')
        ipa=release/'signed.ipa';ipa.write_bytes(b'ipa fixture')
        self.plan['retained_releases']=[
            {'batch':str(release),'artifact':str(p),'reason':'canonical signed release'}
            for p in (archive,ipa)]
        path,_=self.sealed()
        batch.write(self.state/'state.json',{'status':'complete','tracked_outputs':[{'platform':'qa','path':str(release)}]})
        self.assertEqual(self.invoke(path),0)
        self.assertEqual(ipa.read_bytes(),b'ipa fixture')
        self.assertEqual((archive/'binary').read_bytes(),b'archive fixture')

    def test_qa_whole_folder_uses_retention_tool_fast_apply(self):
        qa=self.base/'qa_shots';qa.mkdir()
        new=qa/'old';self.old.rename(new);self.old=new
        self.plan['managed_roots'].append(str(qa));self.plan['retire'][0]['root']=str(new)
        path,_=self.sealed()
        self.assertEqual(self.invoke(path),0)
        self.assertFalse(new.exists())

    def test_orphaned_child_prevents_failure_reconciliation(self):
        path,_=self.sealed()
        self.invoke(path,[sys.executable,'-c','raise SystemExit(8)'])
        state=batch.read(self.state/'state.json');state['child_pid']=os.getpid();batch.write(self.state/'state.json',state)
        with self.assertRaisesRegex(ValueError,'child still exists'): self.invoke(path,resume=True)
        self.assertTrue(self.old.exists())

    def test_protected_failed_output_remains_tracked_after_success(self):
        path,plan=self.sealed()
        plan['protected']=[str(self.kept)];batch.write(path,plan)
        batch.write(self.state/'state.json',{'status':'complete','tracked_outputs':[{'platform':'qa','path':str(self.kept),'failed_or_pending':True}]})
        self.assertEqual(self.invoke(path),0)
        tracked=batch.read(self.state/'state.json')['tracked_outputs']
        self.assertTrue(any(x['path']==str(self.kept) and x.get('failed_or_pending') for x in tracked))

    def test_real_native_cli_cannot_use_qa_plan_to_skip_android_reserve(self):
        path,_=self.sealed()
        batch.write(self.build/'current/receipt.json',{'platform':'android'})
        root=Path(batch.__file__).resolve().parents[2]
        command=[sys.executable,str(root/'tools/storage/build_batch.py'),'run','--plan',str(path),'--',sys.executable,str(root/'tools/release/build_native.py'),str(self.build/'current')]
        result=subprocess.run(command,env={**os.environ,'HOME':str(self.base)},text=True,capture_output=True)
        self.assertEqual(result.returncode,2,result.stderr)
        self.assertIn('cleanup cannot be skipped',result.stderr)
        self.assertTrue(self.old.exists())

    def test_help_stays_available_without_batch(self):
        root=Path(batch.__file__).resolve().parents[2]
        result=subprocess.run([sys.executable,str(root/'tools/release/build_native.py'),'--help'],text=True,capture_output=True)
        self.assertEqual(result.returncode,0,result.stderr)

    def test_exec_lean_retires_old_dir_and_allows_nested_output_and_qa_child(self):
        current = self.build / 'web-current'
        current.mkdir(exist_ok=True)
        nested = current / 'sub'
        module = Path(batch.__file__).resolve()
        receipt = self.base / 'receipts/lean.json'
        cmd = [
            sys.executable, '-c',
            (
                f"import runpy; m=runpy.run_path({str(module)!r});"
                f"m['require_lease'].__globals__['STATE_ROOT']=__import__('pathlib').Path({str(self.state)!r});"
                f"m['require_lease']({str(nested)!r}, 'web');"
                f"m['require_lease']({str(nested)!r}, 'qa');"
                f"assert __import__('pathlib').Path({str(self.old)!r}).exists()"
            ),
        ]
        with patch.object(batch, 'STATE_ROOT', self.state), patch.object(batch, 'activity'), contextlib.redirect_stdout(io.StringIO()):
            rc = batch.exec_lean('web', current, cmd, retire_paths=[self.old], receipt_path=receipt, state_root=self.state)
        self.assertEqual(rc, 0)
        self.assertFalse(self.old.exists())
        self.assertEqual(batch.read(receipt)['status'], 'lean_batch_complete')
        self.assertEqual(batch.read(self.state / 'state.json')['status'], 'complete')

    def test_exec_lean_rejects_outside_destination_and_platform_escalation(self):
        current = self.build / 'qa-current'
        current.mkdir(exist_ok=True)
        module = Path(batch.__file__).resolve()
        outside = self.build / 'other'
        cmd_out = [
            sys.executable, '-c',
            f"import runpy; m=runpy.run_path({str(module)!r});m['require_lease'].__globals__['STATE_ROOT']=__import__('pathlib').Path({str(self.state)!r});m['require_lease']({str(outside)!r}, 'qa')",
        ]
        cmd_esc = [
            sys.executable, '-c',
            f"import runpy; m=runpy.run_path({str(module)!r});m['require_lease'].__globals__['STATE_ROOT']=__import__('pathlib').Path({str(self.state)!r});m['require_lease']({str(current)!r}, 'android')",
        ]
        with patch.object(batch, 'STATE_ROOT', self.state), patch.object(batch, 'activity'), contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            self.assertNotEqual(batch.exec_lean('qa', current, cmd_out, state_root=self.state), 0)
            self.assertNotEqual(batch.exec_lean('qa', current, cmd_esc, state_root=self.state), 0)

    def test_exec_lean_failure_preserves_retire_and_releases_lock(self):
        current = self.build / 'web-fail'
        current.mkdir(exist_ok=True)
        with patch.object(batch, 'STATE_ROOT', self.state), patch.object(batch, 'activity'), contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(batch.exec_lean('web', current, [sys.executable, '-c', 'raise SystemExit(5)'], retire_paths=[self.old], state_root=self.state), 5)
            self.assertTrue(self.old.exists())
            self.assertEqual(batch.read(self.state / 'state.json')['status'], 'complete')
            self.assertEqual(batch.exec_lean('web', current, [sys.executable, '-c', 'pass'], retire_paths=[self.old], state_root=self.state), 0)
        self.assertFalse(self.old.exists())

    def test_exec_lean_refuses_credential_in_retire_dir(self):
        (self.old / 'cert.mobileprovision').write_bytes(b'profile')
        current = self.build / 'web-cred'
        current.mkdir(exist_ok=True)
        with patch.object(batch, 'STATE_ROOT', self.state), patch.object(batch, 'activity'), self.assertRaisesRegex(ValueError, 'provisioning profile'):
            batch.exec_lean('web', current, [sys.executable, '-c', 'pass'], retire_paths=[self.old], state_root=self.state)
        self.assertTrue(self.old.exists())

    def test_prune_registry_drops_missing_entries_and_owned_subpaths(self):
        live = self.build / 'current'
        live_sub = live / 'sub'
        live_sub.mkdir()
        batch.write(self.state / 'state.json', {
            'status': 'complete',
            'tracked_outputs': [
                {'platform': 'web', 'path': str(self.base / 'missing-dir')},
                {'platform': 'web', 'path': str(live), 'owned_outputs': [str(live), str(live_sub), str(live / 'gone')]},
            ],
        })
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(batch.prune_registry(self.state), 0)
        tracked = batch.read(self.state / 'state.json')['tracked_outputs']
        self.assertEqual(len(tracked), 1)
        self.assertEqual(tracked[0]['path'], str(live))
        self.assertEqual(tracked[0]['owned_outputs'], [str(live), str(live_sub)])

    def test_legacy_optional_shared_restore_and_superseded_proof(self):
        self.plan.pop('shared_restore')
        self.plan['retire'] = [{'root': str(self.old), 'proof': 'superseded'}]
        path, _ = self.sealed()
        self.assertEqual(self.invoke(path), 0)
        self.assertFalse(self.old.exists())


if __name__=='__main__': unittest.main()
