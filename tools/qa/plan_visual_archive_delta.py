#!/usr/bin/env python3
"""Plan an immutable content-addressed Drive delta locally; never uploads."""
from __future__ import annotations
import argparse
import copy
import fnmatch
import hashlib
import json
from pathlib import Path
import re
import shutil
import tempfile
import zipfile

import drive_snapshot_state as tracker
import restore_visual_archive as restore


def read(path):return json.loads(Path(path).read_text())
def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(tracker.encoded(value))
def require(ok, message):
    if not ok:raise ValueError(message)
def bound(index_path, index, key):
    row = index[key]; name = restore.logical_path(row['path'])
    path = index_path.parent / name
    require(not path.is_symlink() and path.resolve().is_relative_to(index_path.parent.resolve()) and path.is_file(), 'Unsafe index metadata')
    require(restore.sha256(path) == row['sha256'], 'Index metadata hash mismatch')
    return path
def check_object(path, digest, size):
    require(path.is_file() and not path.is_symlink(), f'Missing regular object: {digest}')
    require(path.stat().st_size == size and restore.sha256(path) == digest, f'Object hash/size mismatch: {digest}')
def split_mapping(value):
    name, separator, path = value.partition('=')
    require(separator and path, 'Mapping must be logical/path=/local/path')
    return restore.logical_path(name), Path(path)


def studio_entrypoint_path(value):
    name = restore.logical_path(value)
    require(re.fullmatch(r'(?:[A-Za-z0-9_-][A-Za-z0-9_.-]*/)*[A-Za-z0-9_-][A-Za-z0-9_.-]*\.html', name),
            'Studio entrypoint must be a safe relative HTML path without URL escapes, query or fragment')
    return name


def require_manifest_entrypoint(value, rows):
    name = studio_entrypoint_path(value)
    require(any(row['logical_path'] == name for row in rows), 'Studio entrypoint is not a file in the restore manifest')
    return name


def prepare(base_index, base_hash, base_objects, snapshot_id, output, trees=(), files=(), excludes=(),
            studio_entrypoint='studio/index.html'):
    base_index, base_objects, output = map(Path, (base_index, base_objects, output))
    require(tracker.IDENTIFIER.fullmatch(snapshot_id), 'Invalid snapshot ID')
    studio_entrypoint = studio_entrypoint_path(studio_entrypoint)
    require(restore.sha256(base_index) == base_hash, 'Prior index hash mismatch')
    prior = read(base_index)
    require(prior.get('schema') == 1 and prior.get('status') == 'content_readback_verified', 'Prior archive content is not verified')
    prior_manifest = bound(base_index, prior, 'file_manifest'); prior_plan = bound(base_index, prior, 'bundle_plan')
    old_rows, _ = restore.read_manifest(prior_manifest)
    old_objects = {row['sha256']:row['bytes'] for row in old_rows}
    require(set(old_objects) == set(prior['objects']), 'Prior object index is incomplete')
    for digest, size in old_objects.items():
        require(prior['objects'][digest]['bytes'] == size, 'Prior object size mismatch')
        check_object(base_objects/digest, digest, size)
    restore.check_empty_output(output)
    require(output.parent.is_dir(), 'Output parent must exist')
    rows = copy.deepcopy(read(prior_manifest)['files']); sources = {}; excluded = []
    def add(name, path, role):
        name = restore.logical_path(name); path = Path(path)
        require(path.is_file() and not path.is_symlink(), f'Input must be a regular file: {name}')
        digest = restore.sha256(path); size = path.stat().st_size
        rows.append({'logical_path':name, 'sha256':digest, 'bytes':size, 'category':role})
        sources.setdefault(digest, (path, size)); return digest
    for prefix, path in trees:
        prefix = restore.logical_path(prefix); path = Path(path).resolve()
        require(path.is_dir(), f'Missing input tree: {prefix}')
        require(not output.resolve().is_relative_to(path), 'Output must not be inside an input tree')
        for source in sorted(path.rglob('*')):
            require(not source.is_symlink(), f'Symlink in input tree: {prefix}')
            if not source.is_file():continue
            name = prefix+'/'+source.relative_to(path).as_posix()
            if any(fnmatch.fnmatchcase(name, pattern) for pattern in excludes):
                excluded.append(name); continue
            add(name, source, 'snapshot_input')
    for name, path in files:add(name, path, 'explicit_evidence')
    # Bind the inherited manifest and full original index as restorable evidence too.
    predecessor = f'archive-records/{prior["snapshot_id"]}'
    restore.logical_path(predecessor)
    for name, path in [('archive-index.json',base_index),('bundle-plan.json',prior_plan),('upload-file-manifest.json',prior_manifest)]:
        add(predecessor+'/'+name, path, 'verified_predecessor_metadata')
    rows.sort(key=lambda row:row['logical_path'])
    expected = {row['sha256']:row['bytes'] for row in rows}
    new_hashes = sorted(set(expected)-set(old_objects))
    # Conservative stored ZIP bound; no splitting or transcoding original objects.
    groups = []; group = []; bound_bytes = 22
    for digest in new_hashes:
        upper_bound = expected[digest] + 250
        require(upper_bound + 22 <= tracker.MAX_BUNDLE_BYTES, f'Original exceeds standalone bundle limit: {digest}')
        if group and bound_bytes + upper_bound > tracker.MAX_BUNDLE_BYTES:
            groups.append(group); group = []; bound_bytes = 22
        group.append(digest); bound_bytes += upper_bound
    if group:groups.append(group)
    with tempfile.TemporaryDirectory(prefix='.visual-delta-',dir=output.parent) as temporary:
        staged = Path(temporary)/'snapshot'; staged.mkdir()
        write(staged/'upload-file-manifest.json', {'schema':1,'files':rows})
        checked_rows, _ = restore.read_manifest(staged/'upload-file-manifest.json')  # Paths, aliases, conflicts.
        require_manifest_entrypoint(studio_entrypoint, checked_rows)
        local_bundles = []; portable_bundles = []; locations = {}
        for digest in new_hashes:
            source, size = sources[digest]; target = staged/'objects'/digest
            target.parent.mkdir(exist_ok=True); shutil.copyfile(source,target); check_object(target,digest,size)
        for number, hashes in enumerate(groups,1):
            key = f'{snapshot_id}-part{number:03}.zip'; path = staged/'bundles'/key; path.parent.mkdir(exist_ok=True)
            members = []
            with zipfile.ZipFile(path,'x',compression=zipfile.ZIP_STORED) as archive:
                for digest in hashes:
                    name = 'objects/'+digest; info = zipfile.ZipInfo(name,date_time=(1980,1,1,0,0,0))
                    info.external_attr = 0o100644 << 16
                    with (staged/'objects'/digest).open('rb') as source, archive.open(info,'w') as dest:shutil.copyfileobj(source,dest)
                    members.append({'logical_path':name,'sha256':digest,'bytes':expected[digest]})
                    locations[digest] = {'sha256':digest,'bytes':expected[digest],'storage':'pending_bundle','bundle_key':key,'member':name}
            require(path.stat().st_size <= tracker.MAX_BUNDLE_BYTES, 'Bundle exceeded 60 MB')
            row = {'key':key, **tracker.fingerprint(path),'mime_type':'application/zip','members':members}
            portable_bundles.append(row); local_bundles.append({**row,'local_path':str((output/'bundles'/key).resolve())})
        full_plan = read(prior_plan)
        write(staged/'bundle-plan.json', {'schema':1,'snapshot_id':snapshot_id,'bundles':full_plan['bundles']+portable_bundles})
        # Only new objects and two metadata documents are upload jobs. Old IDs stay unchanged.
        for name in ('bundle-plan.json','upload-file-manifest.json'):
            local_bundles.append({'key':name,'local_path':str((output/name).resolve()),**tracker.fingerprint(staged/name),'mime_type':'application/json','members':[]})
        write(staged/'delta-upload-plan.json', {'schema':1,'snapshot_id':snapshot_id,'bundles':local_bundles})
        inherited = copy.deepcopy(prior['objects']); inherited.update(locations)
        draft = {'schema':1,'snapshot_id':snapshot_id,'status':'pending_delta_readback',
            'predecessor':{'snapshot_id':prior['snapshot_id'],'archive_index_sha256':base_hash,'folder_id':prior.get('folder_id')},
            'bundle_plan':{'path':'bundle-plan.json','sha256':restore.sha256(staged/'bundle-plan.json')},
            'file_manifest':{'path':'upload-file-manifest.json','sha256':restore.sha256(staged/'upload-file-manifest.json')},
            'bundles':copy.deepcopy(prior['bundles']) + [{**b,'status':'pending_upload'} for b in portable_bundles],
            'objects':inherited,'limitations':copy.deepcopy(prior.get('limitations',[])),
            'entrypoints':{'studio':studio_entrypoint,'previous_recovery':'gallery/index.html'},
            'summary':{'logical_paths':len(rows),'unique_objects':len(expected),'new_objects':len(new_hashes),
                'reused_objects':len(old_objects),'new_object_bytes':sum(expected[h] for h in new_hashes),'new_bundles':len(groups)},
            'packaging_actions':{'captures_created':False,'acceptance_granted':False},
            'capture_acceptance_scope':'Capture dates and acceptance belong to the archived gallery manifest and review evidence; packaging does not grant acceptance.'}
        write(staged/'archive-index.pending.json', draft)
        for digest,(path,size) in sources.items():check_object(path,digest,size)
        require(restore.sha256(base_index)==base_hash,'Prior index changed during planning')
        receipt = {'schema':1,'snapshot_id':snapshot_id,'status':'local_plan_frozen_no_uploads',
            'base_index_sha256':base_hash,'manifest_sha256':draft['file_manifest']['sha256'],
            'bundle_plan_sha256':draft['bundle_plan']['sha256'],'upload_plan_sha256':restore.sha256(staged/'delta-upload-plan.json'),
            **draft['summary'],'studio_entrypoint':studio_entrypoint,'excluded_paths':excluded,'network_access':False,'current_modified':False}
        write(staged/'delta-plan-receipt.json',receipt)
        if output.exists():output.rmdir()
        staged.rename(output)
    tracker.normalize_plan(output/'delta-upload-plan.json')
    return receipt


def finalize(directory, state_path, readback_bundles):
    directory, readback_bundles = Path(directory), Path(readback_bundles)
    draft = read(directory/'archive-index.pending.json'); state = read(state_path)
    require(state['snapshot_id'] == draft['snapshot_id'] and state['plan_sha256'] == restore.sha256(directory/'delta-upload-plan.json'), 'Upload state does not match frozen delta')
    jobs = state['jobs']; plan = read(directory/'delta-upload-plan.json')
    require(set(jobs)-{'__receipt__'} == {row['key'] for row in plan['bundles']}, 'Upload jobs differ from plan')
    for row in plan['bundles']:
        job = jobs[row['key']]
        require(job.get('status')=='verified' and job.get('drive_id') and job.get('remote_sha256')==row['sha256']
                and job.get('remote_bytes')==row['bytes'] and job.get('parent_id')==state['folder_id'], 'Delta raw readback incomplete')
        require(job['sha256']==row['sha256'] and job['bytes']==row['bytes'] and job['members']==row['members'], 'Uploaded job differs from plan')
        tracker.verify_local(row)
        if row['mime_type']=='application/zip':
            downloaded = {**row,'local_path':str(readback_bundles/row['key'])}
            tracker.verify_local(downloaded); tracker.verify_members(downloaded)
    bound(directory/'archive-index.pending.json',draft,'bundle_plan')
    manifest = bound(directory/'archive-index.pending.json',draft,'file_manifest')
    manifest_rows, _ = restore.read_manifest(manifest)
    require_manifest_entrypoint(draft['entrypoints']['studio'], manifest_rows)
    result = copy.deepcopy(draft); result['status']='content_readback_verified'; result['folder_id']=state['folder_id']
    result['verification_scope']='Inherited objects retain predecessor raw-readback evidence; every delta upload has its own raw readback. No new acceptance is inferred.'
    for row in result['bundles']:
        if row.get('status') != 'pending_upload':continue
        job = jobs[row['key']]; row.pop('status'); row.pop('members',None)
        row.update(drive_id=job['drive_id'],readback_sha256=job['remote_sha256'],readback_bytes=job['remote_bytes'],
                   verified_utc=job['verified_utc'],verification='raw_download_sha256_and_byte_count')
    for row in result['objects'].values():
        if row['storage'] != 'pending_bundle':continue
        row.update(storage='bundle',bundle_drive_id=jobs[row['bundle_key']]['drive_id'],
                   verification='member_hash_verified_in_locally_verified_identical_remote_bundle')
    for key in ('bundle_plan','file_manifest'):
        job=jobs[result[key]['path']]; result[key]['drive_id']=job['drive_id']
    destination = directory/'archive-index.json'; raw=tracker.encoded(result)
    if destination.exists():require(destination.read_bytes()==raw,'Immutable final index already differs')
    else:
        with destination.open('xb') as stream:stream.write(raw)
    publication = {'schema':1,'snapshot_id':draft['snapshot_id']+'-index','bundles':[
        {'key':'archive-index.json','local_path':str(destination.resolve()),**tracker.fingerprint(destination),
         'mime_type':'application/json','members':[]}]}
    publication_path=directory/'index-upload-plan.json'; publication_raw=tracker.encoded(publication)
    if publication_path.exists():require(publication_path.read_bytes()==publication_raw,'Immutable index upload plan differs')
    else:publication_path.write_bytes(publication_raw)
    return {'status':'immutable_index_ready_for_upload','archive_index_sha256':restore.sha256(destination),
            'bytes':destination.stat().st_size,'index_upload_plan':'index-upload-plan.json','current_modified':False}


def main():
    parser=argparse.ArgumentParser(description=__doc__); commands=parser.add_subparsers(dest='action',required=True)
    plan=commands.add_parser('prepare')
    for name in ('base-index','base-objects','output'):plan.add_argument('--'+name,type=Path,required=True)
    for name in ('base-index-sha256','snapshot-id'):plan.add_argument('--'+name,required=True)
    plan.add_argument('--tree',action='append',default=[],type=split_mapping); plan.add_argument('--file',action='append',default=[],type=split_mapping)
    plan.add_argument('--exclude',action='append',default=[],help='Explicit logical-path glob to omit; every omitted path is recorded')
    plan.add_argument('--studio-entrypoint',default='studio/index.html',help='Safe relative HTML file present in the full restore manifest; use a dated path for a successor Studio')
    final=commands.add_parser('finalize')
    for name in ('directory','state','readback-bundles'):final.add_argument('--'+name,type=Path,required=True)
    args=parser.parse_args()
    try:
        result=(prepare(args.base_index,args.base_index_sha256,args.base_objects,args.snapshot_id,args.output,args.tree,args.file,args.exclude,args.studio_entrypoint)
                if args.action=='prepare' else finalize(args.directory,args.state,args.readback_bundles))
    except (ValueError,OSError,KeyError,zipfile.BadZipFile) as error:parser.exit(1,f'Delta refused: {error}\n')
    print(json.dumps(result,indent=2))
if __name__=='__main__':main()
