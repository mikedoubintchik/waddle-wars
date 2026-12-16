#!/usr/bin/env python3
"""Clone verified imported assets into an isolated candidate before Godot --import."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import re
import stat

from native_release import sha256, snapshot_file

IMPORT_PREFIX = "res://.godot/imported/"
MD5_PATTERN = re.compile(r'^(source_md5|dest_md5)="([0-9a-f]{32})"', re.M)


def _regular_file(path: Path) -> bool:
    try:
        return stat.S_ISREG(path.lstat().st_mode)
    except OSError:
        return False


def _checked_origin(origin: Path) -> Path:
    if not origin.is_absolute() or origin.is_symlink() or not origin.is_dir():
        raise ValueError(f"Warm import origin must be an explicit existing non-symlink directory: {origin}")
    return origin.resolve()


def seed_verified_imports(project: Path, origins: list[Path], prepared_files: dict[str, str],
                          receipt_path: Path | None = None) -> dict:
    """APFS-clone verified .godot/imported artifacts matching prepared .import and source hashes."""
    if not project.is_absolute() or project.is_symlink() or not project.is_dir():
        raise ValueError("Prepared project directory required for warm import seeding")
    checked_origins = [_checked_origin(origin) for origin in origins]
    dest = project / ".godot/imported"
    dest.mkdir(parents=True, exist_ok=True)
    seeded = 0
    cold: list[str] = []

    for name in sorted(key for key in prepared_files if key.endswith(".import")):
        rel = name[:-len(".import")]
        src = project / rel
        spec = project / name
        if not _regular_file(src) or not _regular_file(spec):
            cold.append(rel)
            continue
        raw = spec.read_text()
        uri = "res://" + rel
        source_line = re.search(r"^source_file=(.+)$", raw, re.M)
        files_line = re.search(r"^dest_files=(.+)$", raw, re.M)
        if not source_line or not files_line:
            cold.append(rel)
            continue
        try:
            parsed_source = json.loads(source_line.group(1))
            parsed_files = json.loads(files_line.group(1))
        except ValueError:
            cold.append(rel)
            continue
        if (parsed_source != uri or not isinstance(parsed_files, list) or not parsed_files
                or not all(isinstance(item, str) and item.startswith(IMPORT_PREFIX)
                           and "/" not in item[len(IMPORT_PREFIX):]
                           and ".." not in item for item in parsed_files)):
            cold.append(rel)
            continue

        with src.open("rb") as stream:
            source_md5 = hashlib.file_digest(stream, "md5").hexdigest()
        md5_name = f"{src.name}-{hashlib.md5(uri.encode()).hexdigest()}.md5"
        hits = [item[len(IMPORT_PREFIX):] for item in parsed_files]

        matched = False
        for origin in checked_origins:
            generated = origin / ".godot/imported"
            md5_path = generated / md5_name
            origin_spec = origin / name
            if (not _regular_file(md5_path) or not _regular_file(origin_spec)
                    or sha256(origin_spec) != prepared_files[name]):
                continue
            info = dict(MD5_PATTERN.findall(md5_path.read_text()))
            if (info.get("source_md5") != source_md5
                    or any(not _regular_file(generated / entry) for entry in hits)):
                continue
            output_md5 = hashlib.md5()
            for entry in hits:
                with (generated / entry).open("rb") as stream:
                    while chunk := stream.read(1024 * 1024):
                        output_md5.update(chunk)
            if info.get("dest_md5") != output_md5.hexdigest():
                continue
            for entry in (*hits, md5_name):
                snapshot_file(generated / entry, dest / entry)
            seeded += 1
            matched = True
            break
        if not matched:
            cold.append(rel)

    summary = {
        "schema_version": 1,
        "seeded": seeded,
        "cold_count": len(cold),
        "uncached_reimport": cold,
        "full_engine_import_required": True,
    }
    if receipt_path is not None:
        receipt_path.parent.mkdir(parents=True, exist_ok=True)
        receipt_path.write_text(json.dumps(summary, indent=2) + "\n")
    return summary
