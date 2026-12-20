#!/usr/bin/env python3
"""Serialize build/QA batches and execute a sealed, bounded retirement on exit.

No age-based deletion. A producer seals explicit inactive trees while their
retained duplicates or verified Drive archive are known. Execution reuses that
proof only while every file identity and tree membership remains unchanged.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import fcntl
import hashlib
import json
import os
from pathlib import Path
import secrets
import re
import shutil
import stat
import subprocess
import sys

STATE_ROOT = Path.home() / 'Library/Application Support/WaddleWarsBuildRetention'
NATIVE_OUTPUTS = Path.home() / 'Library/Application Support/WaddleWarsLaunchCandidates'
LEASE_ENV = ('WADDLE_BUILD_LEASE', 'WADDLE_BUILD_TOKEN')
PROTECTED_SUFFIXES = ('.app', '.xcarchive', '.dsym', '.ipa', '.apk', '.aab', '.apks',
                      '.jks', '.keystore', '.p12', '.p8', '.pem', '.key', '.mobileprovision')


def require(ok, message):
    if not ok:
        raise ValueError(message)


def now():
    return datetime.now(timezone.utc).isoformat()


def read(path):
    return json.loads(Path(path).read_text())


def write(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(path.name + '.new')
    with temporary.open('w') as stream:
        json.dump(value, stream, indent=2)
        stream.write('\n')
    os.replace(temporary, path)


def sha(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def real(path, exists=True):
    path = Path(path)
    require(path.is_absolute() and '..' not in path.parts, 'Absolute paths without traversal required')
    require(not any(p.is_symlink() for p in (path, *path.parents)), f'Symlink path refused: {path}')
    require(not exists or path.exists(), f'Required path missing: {path}')
    return path


def inside(path, root):
    return path == root or root in path.parents


def overlap(a, b):
    return inside(a, b) or inside(b, a)


def stamp(path):
    s = path.lstat()
    return [s.st_dev, s.st_ino, s.st_mode, s.st_size, s.st_mtime_ns, s.st_ctime_ns]


def protected_name(path):
    return any(p.name == '.git' or p.name.lower().endswith(PROTECTED_SUFFIXES)
               or any(x in p.name.lower() for x in ('userdata', 'snapshot.img', 'savegame', 'signing'))
               for p in (Path(path), *Path(path).parents))


def tree(root):
    result = {}
    require(not protected_name(root), f'Protected batch path: {root}')
    for directory, dirs, files in os.walk(real(root), followlinks=False):
        for name in dirs + files:
            path = Path(directory) / name
            require(not path.is_symlink(), f'Linked batch needs targeted dependency review: {path}')
            require(stat.S_ISREG(path.stat().st_mode) or path.is_dir(), f'Unexpected file type: {path}')
            require(name != '.git' and not name.lower().endswith(PROTECTED_SUFFIXES)
                    and not any(x in name.lower() for x in ('userdata', 'snapshot.img', 'savegame', 'signing')), 
                    f'Source history, signed packages and signing material protected: {path}')
            result[str(path.relative_to(root))] = stamp(path)
    return result


def deferred_roots(plan, retired):
    """Explicit owner exception, bound to one named replacement; never deletion proof."""
    result = []
    managed = [real(p) for p in plan['managed_roots']]
    for item in plan.get('deferred_retirement', []):
        root = real(item['root'])
        require(root.is_dir() and any(inside(root, m) and root != m for m in managed),
                'Deferred root must be an exact managed batch directory')
        require(item.get('reason'), 'Deferred retirement needs a reason')
        authorization = real(item['authorization'])
        require(authorization.is_file() and sha(authorization) == item.get('authorization_sha256'),
                'Deferred retirement authorization missing or changed')
        proof = read(authorization)
        require(proof.get('schema') == 1 and proof.get('kind') == 'owner_authorized_retention_deferral'
                and proof.get('authorization') and proof.get('minimum_reserves_and_all_release_gates_unchanged') is True,
                'Explicit owner retention authorization required; other gates unchanged')
        scope = proof.get('batches', {}).get(plan['batch_id'], {})
        require(scope.get('platform') == plan['platform'] and scope.get('current') == plan['current'][0]
                and str(root) in scope.get('roots', []), 'Deferred retirement outside authorized batch scope')
        require(not any(overlap(root, p) for p in retired + result + list(map(Path, plan['current'] + plan['fallback']))),
                'Deferred root overlaps retirement/current/fallback/another deferral')
        require(not any(inside(authorization, p) for p in retired), 'Retention authorization must survive cleanup')
        result.append(root)
    return result


def shape(plan, allow_retired=False):
    require(plan.get('schema') == 1 and plan.get('platform') in ('android', 'ios', 'web', 'web-worker', 'qa', 'sdk'),
            'Retention plan schema/platform required')
    require(plan.get('batch_id') and plan.get('recipe'), 'Batch identity and recreation recipe required')
    current = [real(p, False) for p in plan['current']]
    fallback = [real(p) for p in plan['fallback']]
    require(all(p.is_dir() for p in fallback), 'Fallback directories required')
    require(len(current) == 1 and len(fallback) <= 1, 'One current and at most one fallback per batch/platform')
    require(plan.get('warm_cache'), 'Explicit warm cache required')
    protected = current + fallback + [real(plan['warm_cache'], False)]
    if plan.get('shared_restore'):
        protected.append(real(plan['shared_restore']))
    protected += [real(p) for p in plan['source_roots']] + [real(p) for p in plan.get('protected', [])]
    require(plan['source_roots'] and plan['dependency_roots'], 'Source and bounded dependency roots required')
    sources = [real(p) for p in plan['source_roots']]
    for source in sources:
        top = subprocess.check_output(['git', '-C', str(source), 'rev-parse', '--show-toplevel'], text=True, stderr=subprocess.DEVNULL).strip()
        require(Path(top).resolve() == source, 'Source root must be an actual checkout root')
    require(all(p.is_dir() for p in sources), 'Source checkout roots required')
    allowed = {p / child for p in sources for child in ('build', 'qa_shots')}
    allowed.add(Path.home() / 'Library/Application Support/WaddleWarsLaunchCandidates')
    managed = [real(p) for p in plan['managed_roots']]
    require(all(p in allowed for p in managed), 'Managed roots must be exact checkout/build, checkout/qa_shots or canonical LaunchCandidates')
    require(all(any(inside(p, m) and p != m for m in managed) for p in current), 'Current must be one specific managed batch, never a broad output root')
    owned = [real(p, False) for p in plan['owned_outputs']]
    require(owned and len(owned) == len(set(owned)) and all(inside(p, current[0]) for p in owned),
            'Explicit owned output paths must be within current batch')
    require(current[0] in owned, 'Current must be the exact generation output, not a parent umbrella over owned generations')
    roots = [real(item['root'], not allow_retired) for item in plan['retire']]
    if plan['platform'] == 'web-worker':
        require(current[0] in {source / 'build' / 'web-worker' for source in sources}
                and not fallback and not roots and not plan.get('deferred_retirement')
                and not plan.get('retained_releases'),
                'Worker-only batches reuse build/web-worker and do not retire or defer other builds')
    require(all(r.is_dir() or (allow_retired and not r.exists()) for r in roots), 'Retire only explicit batch directories')
    require(not any(protected_name(r) for r in roots), 'Protected signed/source path cannot be a retirement root')
    require(all(any(inside(r, m) and r != m for m in managed) for r in roots), 'Retire only named batch children')
    require(not any(overlap(a, b) for i, a in enumerate(roots) for b in roots[i + 1:]), 'Overlapping retirements')
    # Source root ancestors may contain build/qa outputs; source files themselves
    # are still outside the strictly bounded managed roots above.
    keep = current + fallback + [real(plan['warm_cache'], False)]
    if plan.get('shared_restore'):
        keep.append(real(plan['shared_restore']))
    keep += [real(p) for p in plan.get('protected', [])]
    for item, root in zip(plan['retire'], roots):
        for kept in keep:
            cache_inside_fallback = item.get('proof') == 'gradle_cache' and kept in fallback and inside(root, kept)
            require(not overlap(root, kept) or cache_inside_fallback, 'Retirement overlaps active/fallback/protected output')
    require(Path(plan['warm_cache']).exists() or inside(Path(plan['warm_cache']), current[0]), 'Future warm cache must belong to current batch')
    for source in map(Path, plan['source_roots']):
        require(not any(inside(source, r) for r in roots), 'Retirement contains source checkout')
    for release in plan.get('retained_releases', []):
        artifact = real(release['artifact'])
        require(release.get('reason') and artifact.name.lower().endswith(PROTECTED_SUFFIXES), 'Retained release needs exact signed artifact and reason')
        require(not any(overlap(artifact, r) for r in roots), 'Retirement overlaps retained signed release')
    deferred_roots(plan, roots)
    receipt = real(plan['receipt'], False)
    proof_paths = [receipt]
    for item in plan['retire']:
        proof_paths += [real(item[k]) for k in ('index', 'current_readback', 'gate_receipt', 'provider_check') if k in item]
    require(not any(inside(p, r) for p in proof_paths for r in roots), 'Receipt and preservation inputs must survive retirement')
    return roots, protected


def archive_objects(item):
    """Use the repository preservation gate, never a dated-folder assumption."""
    index_path, current_path = real(item['index']), real(item['current_readback'])
    gate = read(real(item['gate_receipt']))
    digest = sha(index_path)
    require(gate.get('status') == 'complete' and gate['archive_index']['sha256'] == digest,
            'Archive preservation gate/index mismatch')
    require(gate['full_restore']['status'] == 'restored_and_hash_verified', 'Shared archive restore unverified')
    require(sha(current_path) == gate['CURRENT']['sha256'] and digest in current_path.read_text(),
            'Published CURRENT readback mismatch')
    index = read(index_path)
    require(index.get('status') == 'content_readback_verified', 'Archive object index unverified')
    # Producer performs one cheap provider identity check, not another payload
    # download. Bind that fresh check to these exact index and CURRENT bytes.
    provider = read(real(item['provider_check']))
    require(provider.get('status') == 'unchanged_provider_identity_verified'
            and provider['index_sha256'] == digest
            and provider['current_sha256'] == gate['CURRENT']['sha256'], 'Fresh provider identity proof required')
    age = (datetime.now(timezone.utc) - datetime.fromisoformat(provider['checked_utc'])).total_seconds()
    require(0 <= age <= 24 * 3600, 'Provider identity check older than this batch window')
    proofs = {str(p): sha(real(p)) for p in (index_path, current_path, item['gate_receipt'])}
    return index['objects'], proofs


def cache_inputs(item, root):
    candidate = real(item['candidate'])
    require(root in (candidate / 'gradle-user/caches', candidate / 'gradle-user/wrapper/dists'),
            'Only Gradle dependency/distribution caches are recreatable by this policy')
    receipt_path = candidate / 'receipt.json'
    receipt = read(real(receipt_path))
    require(receipt.get('state') in ('android_upload_artifact_verified_offline',
            'debug_exported_unverified', 'native_integration_compiled_qa_unverified'),
            'Cache source candidate has no successful build receipt')
    base = candidate / 'project/android/build'
    if not base.is_dir():
        base = candidate / 'template'
    inputs = [receipt_path] + [base / p for p in ('build.gradle', 'settings.gradle',
              'gradle/wrapper/gradle-wrapper.properties', 'gradle/wrapper/gradle-wrapper.jar')]
    pins = {}
    for path in inputs:
        real(path)
        require(path.is_file() and not path.read_bytes().startswith(b'version https://git-lfs.github.com/spec/v1'),
                'Gradle recreation input missing or only an LFS pointer')
        pins[str(path)] = {'identity': stamp(path), 'sha256': sha(path)}
    return pins


def seal(plan):
    roots, _ = shape(plan)
    require(not plan.get('pending'), 'Finish targeted preservation before sealing; do not accumulate another batch')
    result = json.loads(json.dumps(plan))
    for item, root in zip(result['retire'], roots):
        mode = item['proof']
        require(mode in ('local_duplicate', 'drive_archive', 'gradle_cache', 'superseded'), 'Only verified exact duplicates, archived trees, Gradle caches, or superseded folders')
        members = tree(root)
        item['root_identity'] = stamp(root)
        item['members'] = members
        item['hashes'] = {}
        if mode == 'local_duplicate':
            retained = real(item['retained_root'])
            require(retained.is_dir(), 'Retained duplicate must be a directory')
            require(not any(overlap(retained, r) for r in roots), 'Retained copy overlaps retired batch')
            item['retained_identity'] = stamp(retained)
            item['retained_members'] = {}
        elif mode == 'drive_archive':
            objects, item['proof_hashes'] = archive_objects(item)
        elif mode == 'gradle_cache':
            item['recreation_inputs'] = cache_inputs(item, root)
        for relative, identity in members.items():
            path = root / relative
            if not stat.S_ISREG(identity[2]):
                continue
            digest = sha(path)
            require(stamp(path) == identity, f'File changed while sealing: {path}')
            if mode == 'local_duplicate':
                other = real(retained / relative)
                require(other.is_file() and other.stat().st_size == identity[3] and sha(other) == digest,
                        f'No exact retained copy: {path}')
                item['retained_members'][relative] = stamp(other)
            elif mode == 'drive_archive':
                obj = objects.get(digest)
                require(obj and obj['bytes'] == identity[3], f'Unpreserved original: {path}')
            item['hashes'][relative] = digest
    result['sealed_utc'] = now()
    return result


def check(plan, progress=None):
    roots, _ = shape(plan, allow_retired=bool(progress))
    progress = progress or {}
    completed = {x['path']: x for x in progress.get('operations', [])}
    require(plan.get('sealed_utc') and not plan.get('pending'), 'Sealed cleanup plan required')
    for item, root in zip(plan['retire'], roots):
        if not completed:
            require(stamp(root) == item['root_identity'] and tree(root) == item['members'],
                    f'Batch changed/new file appeared: {root}; verify only changed items')
        else:
            actual = tree(root) if root.exists() else {}
            require(not set(actual) - set(item['members']), f'New file appeared: {root}')
            for relative, identity in item['members'].items():
                path = root / relative
                if stat.S_ISDIR(identity[2]):
                    require(relative not in actual or actual[relative][:3] == identity[:3], 'Batch directory replaced')
                elif relative in actual:
                    require(actual[relative] == identity, f'Batch changed: {path}')
                else:
                    op = completed.get(str(path))
                    require(op and op['sha256'] == item['hashes'][relative], f'Unexpected missing file: {path}')
                    if op.get('moved_to'):
                        require(sha(real(op['moved_to'])) == op['sha256'], 'Moved record missing/changed')
        if item['proof'] == 'local_duplicate':
            retained = real(item['retained_root'])
            require(stamp(retained) == item['retained_identity'], 'Retained directory identity changed')
            require(all(stamp(real(retained / p)) == identity for p, identity in item['retained_members'].items()),
                    'Retained file identity changed')
        elif item['proof'] == 'gradle_cache':
            for path, proof in item['recreation_inputs'].items():
                require(stamp(real(path)) == proof['identity'], f'Recreation input changed: {path}')
        elif item['proof'] == 'superseded':
            pass
        else:
            _, proofs = archive_objects(item)
            require(proofs == item['proof_hashes'], 'Archive/CURRENT/provider proof changed; reseal targeted plan')
    return roots


def activity(plan, roots):
    def retired(value):
        return any(inside(Path(value), root) for root in roots)
    if not roots:
        return
    # One process/open-file snapshot, bounded to the plan's explicit paths.
    result = subprocess.run(['lsof', '-nP', '-Fn'], text=True, capture_output=True)
    require(result.returncode == 0, 'Open-file check unavailable; cleanup pending')
    require(not any(retired(line[1:]) for line in result.stdout.splitlines() if line.startswith('n')),
            'Retired batch still has open files; cleanup pending')
    processes = subprocess.check_output(['ps', '-axo', 'pid=,command='], text=True)
    require(not any(str(root) in line for root in roots for line in processes.splitlines()
                    if line.split(None, 1)[0] != str(os.getpid())), 'Retired batch referenced by live process')
    for base in plan['dependency_roots']:
        for directory, dirs, files in os.walk(real(base), followlinks=False):
            dirs[:] = [d for d in dirs if d != '.git']
            for name in dirs + files:
                path = Path(directory) / name
                if path.is_symlink() and not retired(path):
                    require(not retired(path.resolve()), f'Live linked consumer: {path}')
    for file in plan.get('live_reference_files', []):
        text = real(file).read_text()
        require(not any(str(root) in text for root in roots), f'Live release reference: {file}')


def free(path):
    s = os.statvfs(path)
    return s.f_bavail * s.f_frsize


def cleanup(plan):
    receipt_path = Path(plan['receipt'])
    receipt_path.parent.mkdir(parents=True, exist_ok=True)
    identity = hashlib.sha256(json.dumps(plan, sort_keys=True).encode()).hexdigest()
    progress = read(receipt_path) if receipt_path.exists() else {}
    journal = receipt_path.with_suffix('.operations.jsonl')
    if progress and journal.exists():
        with journal.open() as stream:
            progress['operations'] = [json.loads(line) for line in stream if line.strip()]
    if progress:
        require(progress.get('plan_identity') == identity, 'Cleanup receipt belongs to another sealed plan')
        require(progress.get('status') == 'cleanup_in_progress', 'Cleanup receipt already completed; do not repeat')
    roots = check(plan, progress)
    activity(plan, roots)
    require(all(Path(p).is_dir() for p in plan['current']), 'Current output missing; no retirement')
    require(Path(plan['warm_cache']).exists(), 'Selected warm cache missing; no retirement')
    if not progress:
        progress = {'schema': 1, 'batch_id': plan['batch_id'], 'status': 'cleanup_in_progress',
                    'plan_identity': identity, 'operations': [], 'available_bytes_before': free(receipt_path.parent)}
        write(receipt_path, progress)
    completed = {x['path']: x for x in progress['operations']}
    records = receipt_path.with_suffix('.records')
    for item, root in zip(plan['retire'], roots):
        def retire_file(relative, identity_stamp):
            if not stat.S_ISREG(identity_stamp[2]):
                return
            path = root / relative
            if not path.exists():
                return  # check() accepted only operations already journaled.
            require(stamp(path) == identity_stamp, f'File changed before unlink: {path}')
            if str(path) not in completed:
                record = path.suffix.lower() in ('.log', '.md', '.jsonl') or (
                    len(Path(relative).parts) == 1 and path.suffix.lower() in ('.json', '.cfg', '.txt'))
                op = {'path': str(path), 'sha256': item['hashes'][relative], 'bytes': identity_stamp[3]}
                if record and identity_stamp[3] <= 2 * 1024 * 1024 and '.godot' not in Path(relative).parts:
                    op['moved_to'] = str(records / hashlib.sha256(str(root).encode()).hexdigest()[:16] / relative)
                progress['operations'].append(op)
                completed[str(path)] = op
                with journal.open('a') as stream:
                    stream.write(json.dumps(op) + '\n')
                    stream.flush()  # Record intent before unlink, without O(n²) receipt rewrites.
            op = completed[str(path)]
            if op.get('moved_to'):
                dest = Path(op['moved_to'])
                real(dest, False)
                dest.parent.mkdir(parents=True, exist_ok=True)
                require(not dest.exists(), 'Retained record destination exists')
                os.rename(path, dest)
            else:
                path.unlink()
        workspace = next((Path(p) for p in plan['source_roots'] if inside(root, Path(p)/'qa_shots')), None)
        if workspace is not None:
            import runpy
            tool = Path(__file__).resolve().parents[1] / 'qa/retire_visual_cache.py'
            # Journaled intent may exist before a file was actually removed.
            missing_done = {p for p in completed if not Path(p).exists()}
            runpy.run_path(str(tool))['apply_sealed_batch'](
                workspace, root, item['members'], missing_done, retire_file)
        else:
            for relative, identity_stamp in item['members'].items():
                retire_file(relative, identity_stamp)
            if root.exists():
                for directory, _, _ in os.walk(root, topdown=False):
                    Path(directory).rmdir()  # Unknown new content stops us; never rmtree.
    require(all(not p.exists() for p in roots), 'Whole-batch retirement incomplete')
    after = free(receipt_path.parent)
    progress.update(status='cleanup_complete', utc=now(), retired_roots=list(map(str, roots)),
                    logical_removed_bytes=sum(x['bytes'] for x in progress['operations'] if not x.get('moved_to')),
                    available_bytes_after=after, actual_available_change_bytes=after-progress['available_bytes_before'],
                    measurement_note='Filesystem availability delta; concurrent unrelated work may affect it.',
                    recipe=plan['recipe'], current=plan['current'], fallback=plan['fallback'],
                    deferred_retirement=plan.get('deferred_retirement', []),
                    warm_cache=plan['warm_cache'], shared_restore=plan.get('shared_restore'))
    write(receipt_path, progress)
    return progress


def require_lease(destination=None, platform=None):
    """CLI boundary guard. Supports both lean exec leases and legacy sealed-plan leases."""
    try:
        state_path = real(os.environ['WADDLE_BUILD_LEASE'])
        require(state_path == STATE_ROOT / 'state.json', 'Noncanonical batch lease path')
        state = read(state_path)
        require(state['token'] == os.environ['WADDLE_BUILD_TOKEN'] and state['status'] == 'building', 'Batch lease inactive')
        os.kill(state['pid'], 0)
        if state.get('mode') == 'lean':
            if destination is not None:
                output = real(Path(destination).absolute(), False)
                allowed_outs = [real(Path(p).absolute(), False) for p in state.get('allow_outputs', [state['current']])]
                require(any(inside(output, allowed_out) for allowed_out in allowed_outs),
                        f'Output absent from lean batch lease: {output}')
            if platform is not None:
                lease_platform = state['platform']
                require(lease_platform == platform or (platform == 'qa' and lease_platform in ('web', 'ios', 'android')),
                        'Batch platform mismatch')
        else:
            require(sha(real(state['plan'])) == state['plan_sha256'], 'Batch plan changed')
            plan = read(state['plan'])
            if destination is not None:
                output = real(Path(destination).absolute(), False)
                require(str(output) in plan['owned_outputs'], f'Output absent from batch plan: {output}')
            if platform is not None:
                require(plan['platform'] == platform, 'Batch platform mismatch')
        with state_path.with_name('batch.lock').open('a') as stream:
            try:
                fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                return
        raise ValueError('Batch wrapper no longer holds its lock')
    except (KeyError, OSError, ValueError) as error:
        raise ValueError('Build/QA requires tools/storage/build_batch.py exec --platform <platform> --current <dir> -- <command> (or run --plan); cleanup cannot be skipped') from error


def guarded_cli(destination=None, platform=None):
    if not any(a in ('-h', '--help') for a in sys.argv[1:]):
        try:
            require_lease(destination, platform)
        except ValueError as error:
            print(str(error), file=sys.stderr)
            raise SystemExit(2)


def run(plan_path, command, state_root=STATE_ROOT, resume=False):
    state_root = real(state_root, False)
    state_root.mkdir(parents=True, exist_ok=True)
    plan_path = real(plan_path)
    plan = read(plan_path)
    require(not any(inside(plan_path, Path(x['root'])) for x in plan['retire']), 'Sealed plan must survive retirement')
    require(command or resume, 'Build command required after --')
    with (state_root / 'batch.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        state_path = state_root / 'state.json'
        prior = read(state_path) if state_path.exists() else {}
        require(not prior.get('native_retirement'), 'Finish pending native build retirement first')
        if resume:
            require(prior.get('status') in ('building', 'cleanup_pending', 'build_failed_pending'), 'No interrupted/pending batch')
            require(prior.get('plan_sha256') == sha(plan_path), 'Resume exact sealed plan; changed proof needs targeted reconciliation')
        else:
            require(prior.get('status') not in ('building', 'cleanup_pending', 'build_failed_pending'),
                    'Previous batch cleanup unfinished; resume it before creating another batch')
            require(not Path(plan['receipt']).exists(), 'New batch requires a fresh cleanup receipt')
            check(plan)
            roots = list(map(Path, (x['root'] for x in plan['retire'])))
            kept = list(map(Path, plan['current'] + plan['fallback']))
            release_batches = []
            release_paths = {}
            for release in plan.get('retained_releases', []):
                root = real(release['batch'])
                artifact = real(release['artifact'])
                require(inside(artifact, root), 'Retained release artifact outside named batch')
                # Preserve exact canonical artifacts/receipts, not an exemption
                # for the entire historical source/cache batch around them.
                exact = [artifact] + [real(p) for p in release.get('records', [])]
                for record in exact[1:]:
                    require(record.is_file() and record.stat().st_size <= 2*1024*1024
                            and record.suffix.lower() in ('.json', '.log', '.md', '.txt', '.cfg'), 'Release record exemption must be small receipt/recipe')
                release_paths.setdefault(root, []).extend(exact)
            for root, exact in release_paths.items():
                for directory, dirs, files in os.walk(root, followlinks=False):
                    dirs[:] = [d for d in dirs if not any(inside(Path(directory)/d, p) for p in roots + exact)]
                    for name in files:
                        path = Path(directory)/name
                        require(any(inside(path, p) for p in roots + exact), f'Historical release batch still has undisposed source/cache: {path}')
                release_batches.append(root)
            kept += release_batches
            deferred = deferred_roots(plan, roots)
            for root in deferred:
                require(any(x['platform'] == plan['platform'] and x['path'] == str(root)
                            for x in prior.get('tracked_outputs', [])),
                        'Deferred retirement must name an already registered output')
            kept += deferred
            for old in prior.get('tracked_outputs', []):
                if old['platform'] == plan['platform'] and Path(old['path']).exists():
                    require(Path(old['path']) in kept or any(inside(Path(old['path']), p) for p in roots)
                            or (old.get('failed_or_pending') and Path(old['path']) in map(Path, plan.get('protected', []))),
                            f"Superseded output omitted from retirement/current/fallback: {old['path']}")
            # An existing generation may run more phases, but its declared
            # destinations cannot grow into another historical batch family.
            for old in prior.get('tracked_outputs', []):
                if old['path'] != plan['current'][0]:
                    continue
                owned = old.get('owned_outputs')
                if owned is None and prior.get('plan') and Path(prior['plan']).is_file():
                    require(prior.get('plan_sha256') == sha(Path(prior['plan'])),
                            'Legacy generation plan changed; targeted registry reconciliation required')
                    previous = read(prior['plan'])
                    if previous.get('current') == plan['current']:
                        owned = previous.get('owned_outputs')
                require(owned is not None and set(plan['owned_outputs']) <= set(owned),
                        'Existing generation ownership cannot expand or be inferred from a legacy parent; '
                        'use an exact successor generation and reconcile the old outputs')
            available = free(state_root)
            reserve = {'android': 10 * 1024**3, 'web': 6 * 1024**3, 'web-worker': 6 * 1024**3}.get(plan['platform'], 0)
            require(available >= reserve, f'Build reserve unavailable: {available / 1e9:.2f} GB free; need {reserve / 1e9:.2f} GB')
            prior = {'status': 'building', 'pid': os.getpid(), 'token': secrets.token_hex(24),
                     'batch_id': plan['batch_id'], 'plan': str(plan_path), 'plan_sha256': sha(plan_path),
                     'tracked_outputs': prior.get('tracked_outputs', []), 'started_utc': now()}
            write(state_path, prior)
            env = dict(os.environ, WADDLE_BUILD_LEASE=str(state_path), WADDLE_BUILD_TOKEN=prior['token'], WADDLE_BATCH_CURRENT=plan['current'][0])
            try:
                child = subprocess.Popen(command, env=env)
                prior['child_pid'] = child.pid
                write(state_path, prior)
                code = child.wait()
                prior['command_exit'] = code
            except BaseException:
                prior['status'] = 'build_failed_pending'
                write(state_path, prior)
                raise
            prior['status'] = 'cleanup_pending' if code == 0 else 'build_failed_pending'
            write(state_path, prior)
            if code:
                print('Build failed; outputs preserved. Inspect failure, then resume bounded cleanup before next batch.', file=sys.stderr)
                return code
        if resume and prior.get('command_exit') != 0:
            if prior.get('child_pid'):
                try:
                    os.kill(prior['child_pid'], 0)
                except ProcessLookupError:
                    pass
                else:
                    raise ValueError('Failed/interrupted build child still exists; preserve lease until it exits')
            owned = [Path(p) for p in plan['owned_outputs'] if Path(p).exists()]
            activity({**plan, 'dependency_roots': [], 'live_reference_files': []}, owned)
            # Failed/interrupted replacement has not passed its checks. Preserve
            # both generations; reconcile the lease so a failed early prepare
            # cannot deadlock every later build. Next plan must account for all
            # surviving tracked outputs and these pending retirement roots.
            tracked = list(prior.get('tracked_outputs', []))
            for path in plan['current'] + [x['root'] for x in plan['retire']]:
                if Path(path).exists() and not any(x['path'] == path for x in tracked):
                    tracked.append({'platform': plan['platform'], 'path': path, 'failed_or_pending': True,
                                    **({'owned_outputs': plan['owned_outputs']} if path in plan['current'] else {})})
            failure = {'status': 'build_failed_outputs_preserved', 'batch_id': plan['batch_id'],
                       'utc': now(), 'pending_retirement_roots': [x['root'] for x in plan['retire']],
                       'reason': 'Replacement failed/interrupted; no successor-dependent deletion authorized',
                       'actual_available_change_bytes': 0, 'current': plan['current']}
            write(plan['receipt'], failure)
            prior.update(status='failed_outputs_preserved', tracked_outputs=tracked, cleanup_receipt=plan['receipt'])
            prior.pop('token', None)
            write(state_path, prior)
            print('Failed batch reconciled; both generations preserved. Next plan must account for pending outputs.')
            return 0
        # Completion and retry use only named sealed paths; never scan for old
        # dated folders or create another archive/restore staging tree.
        try:
            prior_receipt = read(plan['receipt']) if Path(plan['receipt']).exists() else {}
            if resume and prior_receipt.get('status') == 'cleanup_complete':
                require(prior_receipt['plan_identity'] == hashlib.sha256(json.dumps(plan, sort_keys=True).encode()).hexdigest(), 'Completed receipt/plan mismatch')
                require(all(not Path(p).exists() for p in prior_receipt['retired_roots']), 'Retired output reappeared')
                result = prior_receipt
            else:
                result = cleanup(plan)
        except (OSError, ValueError, KeyError) as error:
            prior['status'] = 'cleanup_pending'
            prior['cleanup_error'] = str(error)
            write(state_path, prior)
            raise
        retired = list(map(Path, result['retired_roots']))
        tracked = [x for x in prior.get('tracked_outputs', []) if not any(inside(Path(x['path']), p) for p in retired)]
        tracked = [x for x in tracked if x['platform'] != plan['platform'] or (x.get('failed_or_pending')
                   and any(inside(Path(x['path']), Path(p)) for p in plan.get('protected', [])))]
        previous_outputs = {x['path']: x for x in prior.get('tracked_outputs', [])}
        tracked += [{**previous_outputs.get(p, {}), 'platform': plan['platform'], 'path': p}
                    for p in plan['fallback']]
        tracked += [{'platform': plan['platform'], 'path': p,
                     'owned_outputs': previous_outputs.get(p, {}).get('owned_outputs', plan['owned_outputs']),
                     'generation_started_utc':
                     previous_outputs.get(p, {}).get('generation_started_utc', prior['started_utc'])}
                    for p in plan['current']]
        tracked += [{'platform': plan['platform'], 'path': x['batch'], 'retained_signed_release': x['artifact']} for x in plan.get('retained_releases', [])]
        tracked += [{'platform': plan['platform'], 'path': x['root'], 'deferred_retirement_authorization': x['authorization']} for x in plan.get('deferred_retirement', [])]
        prior.update(status='complete' if prior.get('command_exit') == 0 else 'failed_outputs_preserved',
                     completed_utc=now(), tracked_outputs=tracked, cleanup_receipt=plan['receipt'])
        prior.pop('token', None)
        write(state_path, prior)
        print(f"Cleanup complete: {len(retired)} old folders retired; actual free-space change {result['actual_available_change_bytes'] / 1e9:+.2f} GB; {result['available_bytes_after'] / 1e9:.2f} GB free.")
        return 0


def native_retirement_roots(plan):
    platform = plan['platform']
    require(plan.get('schema') == 1 and platform in ('ios', 'android'), 'Native retirement plan required')
    require(plan['dependency_roots'] and isinstance(plan['live_reference_files'], list),
            'Name the live consumers to check before retirement')
    roots = []
    evidence_paths = []
    for generation in plan['generations']:
        build = generation['build']
        require(type(build) is int and build > 0 and generation['roots'], 'Exact native build number and folders required')
        evidence = real(generation['evidence'])
        evidence_paths.append(evidence)
        receipt = read(evidence)
        if generation['disposition'] == 'owner_named':
            require(receipt.get('kind') == 'owner_named_native_retirement' and receipt.get('authorization')
                    and platform in receipt['platforms'] and build in receipt['build_numbers'],
                    'Owner authorization must name this platform and build')
        else:
            require(generation['disposition'] == 'released' and receipt.get('platform') == platform
                    and receipt.get('build') == build and receipt.get('store_state') in
                    ({'READY_FOR_SALE', 'READY_FOR_DISTRIBUTION'} if platform == 'ios' else {'completed'})
                    and receipt.get('public_release_verified') is True, 'Verified public release receipt required')
        for name in generation['roots']:
            root = real(name, False)
            require(root.parent == NATIVE_OUTPUTS and re.fullmatch(rf'{platform}-[A-Za-z0-9_-]+-b{build}(?:-r[0-9]+)?', root.name),
                    'Use a direct native candidate folder matching the platform and build number')
            require(root not in roots, 'Duplicate retirement folder')
            roots.append(root)
    require(roots, 'No native build folders specified')
    records = [*evidence_paths, real(plan['receipt'], False), *map(real, plan['live_reference_files'])]
    require(not any(inside(p, root) for p in records for root in roots), 'Evidence must survive retirement')
    return roots


def check_native_contents(root):
    # Links in Xcode build products are disposable directory entries. rmtree never follows them.
    # Keep credentials, source repositories and device state out of generated-build disposal.
    for base, dirs, files in os.walk(root, followlinks=False, onerror=raise_os_error):
        for name in dirs + files:
            lower = name.lower()
            require(lower != '.git' and not lower.endswith(('.jks', '.keystore', '.p12', '.pfx', '.p8', '.pem', '.key'))
                    and not lower.startswith(('userdata', 'snapshot.img', 'savegame')),
                    f'Protected credential, source history or device state inside retired build: {Path(base)/name}')


def raise_os_error(error):
    raise error


def retire_native(plan_path):
    plan_path = real(plan_path)
    plan = read(plan_path)
    roots = native_retirement_roots(plan)
    receipt = real(plan['receipt'], False)
    require(not any(inside(plan_path, root) for root in roots), 'Retirement plan must survive')
    identity = sha(plan_path)
    STATE_ROOT.mkdir(parents=True, exist_ok=True)
    with (STATE_ROOT / 'batch.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        registry = STATE_ROOT / 'state.json'
        state = read(registry) if registry.exists() else {}
        require(state.get('status') not in ('building', 'cleanup_pending', 'build_failed_pending'),
                'A build or its cleanup is in progress')
        pending = state.get('native_retirement')
        if pending is None and receipt.exists():
            done = read(receipt)
            require(done.get('plan_sha256') == identity and done.get('status') == 'native_retirement_complete'
                    and all(not root.exists() for root in roots), 'Previous receipt differs or retired build reappeared')
            return 0
        if pending is None:
            require(all(root.is_dir() for root in roots), 'An explicitly named native build folder is missing')
            activity(plan, roots)
            for root in roots:
                check_native_contents(root)
            pending = {'plan_sha256': identity, 'available_before': free(STATE_ROOT), 'folders': {}}
            for root in roots:
                tomb = root.with_name('.retiring-' + root.name + '-' + secrets.token_hex(8))
                require(not tomb.exists() and not tomb.is_symlink(), 'Retirement destination occupied')
                pending['folders'][str(root)] = {'inode': stamp(root)[:2], 'tomb': str(tomb)}
            state['native_retirement'] = pending
            write(registry, state)
        require(pending['plan_sha256'] == identity, 'Resume the pending native retirement plan first')
        for root in roots:
            entry = pending['folders'][str(root)]
            tomb = real(entry['tomb'], False)
            require(tomb.parent == root.parent and tomb.name.startswith('.retiring-' + root.name + '-'),
                    'Invalid pending retirement path')
            if root.exists():
                require(root.is_dir() and stamp(root)[:2] == entry['inode'] and not tomb.exists(),
                        'Retired generation replaced or destination occupied')
                root.rename(tomb)
            if tomb.exists():
                require(tomb.is_dir() and stamp(tomb)[:2] == entry['inode'], 'Quarantined folder replaced')
                shutil.rmtree(tomb)
        state['tracked_outputs'] = [entry for entry in state.get('tracked_outputs', [])
                                    if not any(inside(Path(entry['path']), root) for root in roots)]
        write(receipt, {'status': 'native_retirement_complete', 'utc': now(), 'plan_sha256': identity,
                        'retired_roots': [str(root) for root in roots],
                        'available_before': pending['available_before'], 'available_after': free(STATE_ROOT)})
        del state['native_retirement']
        write(registry, state)
        return 0


def _resolve_source_root(current_path):
    probe = Path(current_path).absolute().parent
    while not probe.exists() and probe != probe.parent:
        probe = probe.parent
    for candidate in (probe, Path(__file__).resolve().parents[2]):
        try:
            top = subprocess.check_output(['git', '-C', str(candidate), 'rev-parse', '--show-toplevel'],
                                          text=True, stderr=subprocess.DEVNULL).strip()
            if top:
                return Path(top).resolve()
        except (OSError, subprocess.CalledProcessError):
            continue
    return Path(__file__).resolve().parents[2]


def _check_lean_retire_contents(root):
    check_native_contents(root)
    for base, dirs, files in os.walk(root, followlinks=False, onerror=raise_os_error):
        for name in dirs + files:
            require(not name.lower().endswith('.mobileprovision'),
                    f'Protected provisioning profile inside retired dir: {Path(base)/name}')


def exec_lean(platform, current_path, command, retire_paths=(), allow_outputs=(), receipt_path=None, state_root=STATE_ROOT):
    """Single-command lean build/QA lock with automatic superseded-dir cleanup on exit 0."""
    require(platform in ('android', 'ios', 'web', 'web-worker', 'qa', 'sdk'), 'Valid platform required')
    if command[:1] == ['--']:
        command = command[1:]
    require(command, 'Build command required after --')
    state_root = real(state_root, False)
    state_root.mkdir(parents=True, exist_ok=True)
    current = real(Path(current_path).absolute(), False)
    source_root = _resolve_source_root(current)
    allowed = {source_root / 'build', source_root / 'qa_shots', NATIVE_OUTPUTS}
    require(any(inside(current, m) and current != m for m in allowed),
            f'Current output must be inside managed build/qa_shots/LaunchCandidates: {current}')
    extra_roots = [real(Path(p).absolute(), False) for p in allow_outputs]
    for extra in extra_roots:
        require(any(inside(extra, m) and extra != m for m in allowed),
                f'Allowed output must be inside managed build/qa_shots/LaunchCandidates: {extra}')
    retire_roots = [real(Path(p).absolute(), False) for p in retire_paths]
    all_kept = [current, *extra_roots]
    for i, root in enumerate(retire_roots):
        require(any(inside(root, m) and root != m for m in allowed),
                f'Retire path must be inside managed build/qa_shots/LaunchCandidates: {root}')
        require(not any(overlap(root, k) for k in all_kept),
                f'Retire path overlaps current/allowed output: {root}')
        require(not inside(source_root, root), f'Retire path contains source checkout: {root}')
        require(not any(overlap(root, other) for other in retire_roots[i + 1:]),
                f'Overlapping retire paths: {root}')
        if root.exists():
            require(root.is_dir(), f'Retire path must be a directory: {root}')
            _check_lean_retire_contents(root)
    existing_retire = [r for r in retire_roots if r.exists()]
    if existing_retire:
        activity({'dependency_roots': [str(source_root)], 'live_reference_files': []}, existing_retire)
    with (state_root / 'batch.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        state_path = state_root / 'state.json'
        prior = read(state_path) if state_path.exists() else {}
        require(not prior.get('native_retirement'), 'Finish pending native build retirement first')
        require(prior.get('status') not in ('building', 'cleanup_pending', 'build_failed_pending'),
                'Previous batch unfinished; reconcile before starting another build')
        available = free(state_root)
        reserve = {'android': 10 * 1024**3, 'web': 6 * 1024**3, 'web-worker': 6 * 1024**3}.get(platform, 0)
        require(available >= reserve, f'Build reserve unavailable: {available / 1e9:.2f} GB free; need {reserve / 1e9:.2f} GB')
        token = secrets.token_hex(24)
        started = now()
        prior_tracked = list(prior.get('tracked_outputs', []))
        lease_state = {
            'mode': 'lean',
            'status': 'building',
            'pid': os.getpid(),
            'token': token,
            'platform': platform,
            'current': str(current),
            'allow_outputs': [str(current), *map(str, extra_roots)],
            'tracked_outputs': prior_tracked,
            'started_utc': started,
        }
        write(state_path, lease_state)
        env = dict(os.environ, WADDLE_BUILD_LEASE=str(state_path), WADDLE_BUILD_TOKEN=token, WADDLE_BATCH_CURRENT=str(current))
        try:
            child = subprocess.Popen(command, env=env)
            lease_state['child_pid'] = child.pid
            write(state_path, lease_state)
            code = child.wait()
        except BaseException:
            lease_state.pop('token', None)
            lease_state['status'] = 'complete'
            lease_state['last_failed_exit'] = -1
            write(state_path, lease_state)
            raise
        if code != 0:
            lease_state.pop('token', None)
            lease_state['status'] = 'complete'
            lease_state['last_failed_exit'] = code
            write(state_path, lease_state)
            print(f'Build failed (exit {code}); retire targets preserved and lock released.', file=sys.stderr)
            return code
        existing_after = [r for r in retire_roots if r.exists()]
        if existing_after:
            activity({'dependency_roots': [str(source_root)], 'live_reference_files': []}, existing_after)
            for root in existing_after:
                _check_lean_retire_contents(root)
        before = free(state_root)
        for root in existing_after:
            shutil.rmtree(root)
        after = free(state_root)
        kept_tracked = [
            x for x in prior_tracked
            if Path(x['path']).exists()
            and not any(overlap(Path(x['path']), r) for r in retire_roots)
            and Path(x['path']) != current
        ]
        if current.exists():
            kept_tracked.append({
                'platform': platform,
                'path': str(current),
                'owned_outputs': [str(current)],
                'generation_started_utc': started,
            })
        lease_state.pop('token', None)
        lease_state.pop('child_pid', None)
        lease_state.update(status='complete', completed_utc=now(), tracked_outputs=kept_tracked)
        write(state_path, lease_state)
        if receipt_path is not None:
            write(receipt_path, {
                'status': 'lean_batch_complete',
                'utc': now(),
                'platform': platform,
                'current': str(current),
                'retired_roots': [str(r) for r in existing_after],
                'available_bytes_before': before,
                'available_bytes_after': after,
                'actual_available_change_bytes': after - before,
            })
        print(f'Lean batch complete: {len(existing_after)} old dirs retired; actual free-space change {(after - before) / 1e9:+.2f} GB; {after / 1e9:.2f} GB free.')
        return 0


def prune_registry(state_root=STATE_ROOT):
    """Drop deleted paths from state.json tracked_outputs without touching disk contents."""
    state_root = real(state_root, False)
    state_root.mkdir(parents=True, exist_ok=True)
    with (state_root / 'batch.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        state_path = state_root / 'state.json'
        if not state_path.exists():
            print('Registry empty (no state.json).')
            return 0
        state = read(state_path)
        require(not state.get('native_retirement'), 'Finish pending native build retirement first')
        require(state.get('status') not in ('building', 'cleanup_pending', 'build_failed_pending'),
                'A build or its cleanup is in progress')
        before_entries = state.get('tracked_outputs', [])
        surviving = []
        removed = []
        for entry in before_entries:
            path = entry.get('path', '')
            if path and Path(path).exists():
                cleaned = dict(entry)
                if 'owned_outputs' in cleaned and isinstance(cleaned['owned_outputs'], list):
                    cleaned['owned_outputs'] = [
                        p for p in cleaned['owned_outputs']
                        if p == path or Path(p).exists()
                    ]
                surviving.append(cleaned)
            else:
                removed.append(path)
        state['tracked_outputs'] = surviving
        write(state_path, state)
        print(f'Registry pruned: removed {len(removed)} missing entries; {len(surviving)} active entries remain.')
        for p in removed:
            print(f'  pruned: {p}')
        return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='action', required=True)
    p = sub.add_parser('exec')
    p.add_argument('--platform', required=True, choices=('android', 'ios', 'web', 'web-worker', 'qa', 'sdk'))
    p.add_argument('--current', required=True, type=Path)
    p.add_argument('--allow-output', action='append', default=[], type=Path)
    p.add_argument('--retire', action='append', default=[], type=Path)
    p.add_argument('--receipt', type=Path)
    p.add_argument('command', nargs=argparse.REMAINDER)
    sub.add_parser('prune-registry')
    p = sub.add_parser('seal'); p.add_argument('--plan', required=True, type=Path); p.add_argument('--output', required=True, type=Path)
    for name in ('run', 'resume'):
        p = sub.add_parser(name); p.add_argument('--plan', required=True, type=Path)
        if name == 'run':
            p.add_argument('command', nargs=argparse.REMAINDER)
    p = sub.add_parser('retire-native'); p.add_argument('--plan', required=True, type=Path)
    p = sub.add_parser('check-lease'); p.add_argument('--output', type=Path); p.add_argument('--platform')
    args = parser.parse_args()
    try:
        if args.action == 'exec':
            return exec_lean(args.platform, args.current, args.command, args.retire, args.allow_output, args.receipt)
        if args.action == 'prune-registry':
            return prune_registry()
        if args.action == 'seal':
            require(not args.output.exists(), 'Sealed plan must be a new file')
            write(args.output, seal(read(args.plan)))
            return 0
        if args.action == 'retire-native':
            return retire_native(args.plan)
        if args.action == 'check-lease':
            require_lease(args.output, args.platform); return 0
        command = getattr(args, 'command', [])
        if command[:1] == ['--']:
            command = command[1:]
        return run(args.plan, command, resume=args.action == 'resume')
    except (OSError, KeyError, ValueError) as error:
        print(f'Build batch incomplete: {error}', file=sys.stderr)
        return 2


if __name__ == '__main__':
    raise SystemExit(main())
