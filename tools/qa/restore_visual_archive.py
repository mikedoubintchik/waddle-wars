#!/usr/bin/env python3
"""Restore a visual archive from local SHA-256 objects; never accesses a network."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import tempfile
import unicodedata


def sha256(path: Path) -> str:
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def logical_path(value: object) -> str:
    if not isinstance(value, str) or not value or '\\' in value or ':' in value:
        raise ValueError(f'Unsafe logical path: {value!r}')
    if any(ord(char) < 32 or ord(char) == 127 for char in value):
        raise ValueError(f'Unsafe logical path: {value!r}')
    if PurePosixPath(value).is_absolute() or any(part in ('', '.', '..') for part in value.split('/')):
        raise ValueError(f'Unsafe logical path: {value!r}')
    return value


def read_manifest(path: Path) -> tuple[list[dict], str]:
    raw = path.read_bytes()
    data = json.loads(raw)
    if not isinstance(data, dict) or type(data.get('schema')) is not int or data['schema'] != 1:
        raise ValueError('Manifest schema must be integer 1')
    files = data.get('files')
    if not isinstance(files, list) or not files:
        raise ValueError('Manifest files must be a nonempty list')
    result, paths, objects = [], set(), {}
    for entry in files:
        if not isinstance(entry, dict):
            raise ValueError('Every manifest file must be an object')
        name = logical_path(entry.get('logical_path'))
        key = unicodedata.normalize('NFC', name).casefold()
        if key in paths:
            raise ValueError(f'Duplicate logical path (including case/Unicode aliases): {name}')
        paths.add(key)
        digest, size = entry.get('sha256'), entry.get('bytes')
        if not isinstance(digest, str) or not re.fullmatch(r'[0-9a-f]{64}', digest):
            raise ValueError(f'Invalid SHA-256 for {name}')
        if type(size) is not int or size < 0:
            raise ValueError(f'Invalid byte size for {name}')
        if digest in objects and objects[digest] != size:
            raise ValueError(f'Conflicting byte sizes for object {digest}')
        objects[digest] = size
        result.append({'logical_path': name, 'sha256': digest, 'bytes': size})
    for name in paths:
        if any(str(parent) in paths for parent in PurePosixPath(name).parents if str(parent) != '.'):
            raise ValueError(f'File/directory path collision: {name}')
    return result, hashlib.sha256(raw).hexdigest()


def check_empty_output(output: Path) -> None:
    if output.is_symlink():
        raise ValueError('Output must not be a symlink')
    if output.exists() and (not output.is_dir() or any(output.iterdir())):
        raise ValueError('Output must be an empty directory or a new path')


def restore(manifest: Path, objects: Path, output: Path) -> dict:
    manifest, objects, output = Path(manifest), Path(objects), Path(output)
    files, manifest_hash = read_manifest(manifest)
    if objects.is_symlink() or not objects.is_dir():
        raise ValueError('Objects must be a real directory, not a symlink')
    objects = objects.resolve()
    check_empty_output(output)
    output = output.resolve()
    if not output.parent.is_dir():
        raise ValueError('Output parent directory must already exist')

    checked = set()
    for entry in files:
        digest = entry['sha256']
        if digest in checked:
            continue
        source = objects / digest
        try:
            info = source.lstat()
        except FileNotFoundError as error:
            raise ValueError(f'Missing original object {digest} for {entry["logical_path"]}') from error
        if not stat.S_ISREG(info.st_mode):
            raise ValueError(f'Object must be a regular file, not a symlink: {digest}')
        if info.st_size != entry['bytes']:
            raise ValueError(f'Object byte size mismatch: {digest}')
        if sha256(source) != digest:
            raise ValueError(f'Object SHA-256 mismatch: {digest}')
        checked.add(digest)

    # Stage only after the entire inventory passes. Never expose a partial restore.
    with tempfile.TemporaryDirectory(prefix='.visual-archive-restore-', dir=output.parent) as temporary:
        staged = Path(temporary) / 'payload'
        staged.mkdir()
        for entry in files:
            target = staged.joinpath(*entry['logical_path'].split('/'))
            if not target.resolve().is_relative_to(staged):
                raise ValueError(f'Output path escapes staging directory: {entry["logical_path"]}')
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(objects / entry['sha256'], target)
            if target.stat().st_size != entry['bytes'] or sha256(target) != entry['sha256']:
                raise ValueError(f'Object changed while copying: {entry["logical_path"]}')
        if sha256(manifest) != manifest_hash:
            raise ValueError('Manifest changed during restore')
        check_empty_output(output)
        os.replace(staged, output)
    return {
        'status': 'restored_and_hash_verified', 'manifest_sha256': manifest_hash,
        'logical_files': len(files), 'unique_objects': len(checked),
        'restored_bytes': sum(entry['bytes'] for entry in files), 'output': str(output),
        'network_access': False, 'new_capture_or_acceptance': False,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--manifest', type=Path, required=True)
    parser.add_argument('--objects', type=Path, required=True, help='Directory of verified files named by SHA-256')
    parser.add_argument('--output', type=Path, required=True, help='Empty directory or new path under an existing parent')
    arguments = parser.parse_args()
    try:
        receipt = restore(arguments.manifest, arguments.objects, arguments.output)
    except (ValueError, OSError) as error:
        parser.exit(1, f'Restore refused: {error}\n')
    print(json.dumps(receipt, indent=2))


if __name__ == '__main__':
    main()
