#!/usr/bin/env python3
"""Retire explicit QA cache roots after verified archival; dry-run by default.

No network calls, age-based deletion, source deletion, or archive publication.
The operator must complete visual_archive.md's preservation gate first.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import zipfile


def fingerprint(path):
    with Path(path).open("rb") as source:
        digest = hashlib.file_digest(source, "sha256").hexdigest()
    return {"sha256": digest, "bytes": Path(path).stat().st_size}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def inventory(root):
    files, links = [], []
    pending = [Path(root)]
    while pending:
        directory = pending.pop()
        with os.scandir(directory) as entries:
            for entry in entries:
                path = Path(entry.path)
                if entry.is_symlink():
                    links.append(path)
                elif entry.is_dir(follow_symlinks=False):
                    pending.append(path)
                else:
                    files.append(path)
    return files, links


def plan(workspace, roots, keep, dependencies, index, archive_zip=None):
    workspace = Path(workspace).resolve(strict=True)
    qa = workspace / "qa_shots"
    roots = [Path(p).absolute() for p in roots]
    keep = [Path(p).absolute() for p in keep]
    require(keep and roots, "Explicit retained and retired roots required")
    require(len(roots) == len(set(roots)), "Duplicate retirement roots")
    for root in roots:
        require(root.resolve(strict=True) == root and root.is_relative_to(qa)
                and root != qa and root.is_dir(), "Retire only real directories below qa_shots")
        require(not any(root.is_relative_to(k) or k.is_relative_to(root) for k in keep),
                "Retirement overlaps retained cache")
    require(all(k.is_dir() for k in keep), "Retained cache missing")
    require(not any(a != b and a.is_relative_to(b) for a in roots for b in roots),
            "Retirement roots overlap")
    root_set = set(roots)
    def inside_retired(path):
        return path in root_set or any(parent in root_set for parent in path.parents)
    for dependency in dependencies:
        _, links = inventory(Path(dependency))
        for link in links:
            if inside_retired(link):
                continue
            target = link.resolve()
            require(not inside_retired(target),
                    f"Live dependency must be rebound first: {link}")
    require(index.get("status") == "content_readback_verified", "Archive index unverified")
    objects = dict(index["objects"])
    for obj in index["objects"].values():
        for part in obj.get("chunks", []):
            require(part.get("readback_sha256") == part["sha256"]
                    and part.get("readback_bytes") == part["bytes"], "Unverified original part")
            objects[part["sha256"]] = part
    audit = {}
    if archive_zip:
        with zipfile.ZipFile(archive_zip) as archive:
            manifest = json.loads(archive.read("AUDIT-MANIFEST.json"))
            for item in manifest["files"]:
                data = archive.read(item["name"])
                require(len(data) == item["bytes"]
                        and hashlib.sha256(data).hexdigest() == item["sha256"], "Audit member changed")
                audit[item["name"]] = item
    records, symlinks = [], []
    for root in roots:
        files, links = inventory(root)
        symlinks += [{"path": str(p), "target": os.readlink(p)} for p in links]
        for path in files:
            require(path.is_file(), f"Unexpected non-file in cache: {path}")
            observed = fingerprint(path)
            obj = objects.get(observed["sha256"])
            archived = obj and obj["bytes"] == observed["bytes"]
            member = audit.get(str(path.relative_to(workspace)))
            backed = member and all(member[k] == observed[k] for k in observed)
            require(archived or backed, f"Unpreserved file: {path}")
            records.append({"path": str(path), **observed,
                            "preservation": "verified_drive_object" if archived else "verified_audit_member"})
    return {"files": records, "symlinks": symlinks, "roots": list(map(str, roots)),
            "file_count": len(records), "logical_bytes": sum(r["bytes"] for r in records)}


def apply_plan(value):
    # Recheck the entire frozen plan before the first unlink.
    for item in value["files"]:
        path = Path(item["path"])
        require(path.resolve(strict=True) == path and fingerprint(path) ==
                {k: item[k] for k in ("sha256", "bytes")}, "Cache changed after planning")
    for item in value["symlinks"]:
        require(os.readlink(item["path"]) == item["target"], "Cache link changed after planning")
    for item in value["files"] + value["symlinks"]:
        Path(item["path"]).unlink()
    for root in value["roots"]:
        for directory, _, _ in os.walk(root, topdown=False, followlinks=False):
            Path(directory).rmdir()  # New concurrent files stop retirement; never rmtree.



def apply_sealed_batch(workspace, root, members, completed_paths, retire_file):
    """Fast path for a producer-sealed batch, after preservation/activity gates.

    Caller checks archive/CURRENT and retained dependencies. This entrypoint
    owns explicit QA-root membership and final apply; no payload rehash/download.
    retire_file journals and either unlinks or moves each preserved small record.
    """
    import stat
    root, workspace = Path(root), Path(workspace)
    require(root.is_absolute() and root != workspace / "qa_shots"
            and root.is_relative_to(workspace / "qa_shots"), "Only named QA batch children")
    if not root.exists():
        require(all(str(root / name) in completed_paths for name, value in members.items()
                    if stat.S_ISREG(value[2])), "Missing QA batch lacks retirement journal")
        return
    require(root.resolve(strict=True) == root and root.is_dir(), "Real QA batch directory required")
    files, links = inventory(root)
    require(not links, "Linked QA batch requires targeted dependency review")
    expected = {str(root / name): value for name, value in members.items() if stat.S_ISREG(value[2])}
    require(set(map(str, files)) == set(expected) - completed_paths,
            "QA batch membership changed after sealing")
    for path in files:
        s = path.lstat()
        require([s.st_dev, s.st_ino, s.st_mode, s.st_size, s.st_mtime_ns, s.st_ctime_ns] == expected[str(path)],
                "Sealed QA file identity changed")
    for path in files:
        retire_file(str(path.relative_to(root)), expected[str(path)])
    for directory, _, _ in os.walk(root, topdown=False, followlinks=False):
        Path(directory).rmdir()  # Never rmtree; unknown new files stop retirement.


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for flag in ("workspace", "index", "index-sha256", "current-readback", "gate-receipt", "receipt"):
        parser.add_argument("--" + flag, required=True)
    for flag in ("retire-root", "keep-root", "dependency-root"):
        parser.add_argument("--" + flag, action="append", required=True)
    parser.add_argument("--audit-zip")
    parser.add_argument("--audit-receipt")
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    require(fingerprint(args.index)["sha256"] == args.index_sha256, "Index identity changed")
    gate = json.loads(Path(args.gate_receipt).read_text())
    require(gate.get("status") == "complete"
            and gate["archive_index"]["sha256"] == args.index_sha256
            and gate["full_restore"]["status"] == "restored_and_hash_verified", "Preservation gate incomplete")
    require(fingerprint(args.current_readback)["sha256"] == gate["CURRENT"]["sha256"]
            and args.index_sha256 in Path(args.current_readback).read_text(), "CURRENT identity changed")
    if args.audit_zip:
        require(args.audit_receipt, "Audit ZIP requires Drive readback receipt")
        audit = json.loads(Path(args.audit_receipt).read_text())
        require(audit.get("readback_verified") is True and audit.get("drive_id")
                and fingerprint(args.audit_zip) == {k: audit[k] for k in ("sha256", "bytes")},
                "Audit ZIP lacks matching Drive readback")
    value = plan(args.workspace, args.retire_root, args.keep_root, args.dependency_root,
                 json.loads(Path(args.index).read_text()), args.audit_zip)
    receipt = Path(args.receipt).absolute()
    require(not any(receipt.is_relative_to(Path(r)) for r in value["roots"]), "Receipt inside retired root")
    value.update(status="planned", archive_index_sha256=args.index_sha256)
    receipt.write_text(json.dumps(value, indent=2) + "\n")
    if args.apply:
        apply_plan(value)
        value["status"] = "retired"
        receipt.write_text(json.dumps(value, indent=2) + "\n")
    print(json.dumps({k: value[k] for k in ("status", "file_count", "logical_bytes")}))


if __name__ == "__main__":
    main()
