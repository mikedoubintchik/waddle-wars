#!/usr/bin/env python3
"""Local-only immutable Drive snapshot state. Never reads credentials or uploads.

Upload and raw-readback are performed by the connected Drive tools. This helper
records only fixed identifiers, file hashes, sizes and safe archive member paths.
"""
from __future__ import annotations

import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import fcntl
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import tempfile
import zipfile

MAX_BUNDLE_BYTES = 60_000_000
SHA = re.compile(r"[0-9a-f]{64}\Z")
IDENTIFIER = re.compile(r"[A-Za-z0-9_-]{1,200}\Z")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def now():
    return datetime.now(timezone.utc).isoformat()


def encoded(value):
    return (json.dumps(value, indent=2, sort_keys=True) + "\n").encode()


def fingerprint(path):
    digest = hashlib.sha256()
    size = 0
    with Path(path).open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
            size += len(block)
    return {"sha256": digest.hexdigest(), "bytes": size}


def safe_member(value):
    require(isinstance(value, dict), "Invalid member record")
    name = value.get("logical_path", "")
    require(isinstance(name, str) and name and "\\" not in name and "\x00" not in name
            and not PurePosixPath(name).is_absolute() and ".." not in name.split("/"), "Unsafe archive member path")
    require(SHA.fullmatch(value.get("sha256", "")) is not None, "Invalid member SHA256")
    require(isinstance(value.get("bytes"), int) and value["bytes"] >= 0, "Invalid member size")
    return {"logical_path": name, "sha256": value["sha256"], "bytes": value["bytes"]}


def verify_local(job):
    observed = fingerprint(job["local_path"])
    require(observed == {"sha256": job["sha256"], "bytes": job["bytes"]}, "Local bytes changed")
    return {"local_path": job["local_path"], **observed}


def verify_members(job):
    if not job["members"]:
        return
    require(job["mime_type"] == "application/zip", "Members require a ZIP bundle")
    with zipfile.ZipFile(job["local_path"]) as archive:
        names = [i.filename for i in archive.infolist() if not i.is_dir()]
        require(len(names) == len(set(names)) and set(names) == {m["logical_path"] for m in job["members"]}, "ZIP entries do not match member manifest")
        for member in job["members"]:
            digest, size = hashlib.sha256(), 0
            with archive.open(member["logical_path"]) as source:
                for block in iter(lambda: source.read(1024 * 1024), b""):
                    digest.update(block)
                    size += len(block)
            require(size == member["bytes"] and digest.hexdigest() == member["sha256"], "ZIP member hash or size mismatch")


def normalize_plan(path):
    raw = Path(path).read_bytes()
    plan = json.loads(raw)
    require(plan.get("schema") == 1, "Unsupported plan schema")
    snapshot = plan.get("snapshot_id", "")
    require(isinstance(snapshot, str) and IDENTIFIER.fullmatch(snapshot), "Invalid snapshot ID")
    jobs = plan.get("bundles")
    require(isinstance(jobs, list) and jobs, "No bundle jobs")
    normalized, all_members = {}, set()
    for item in jobs:
        key = item.get("key", "")
        require(isinstance(key, str) and key and Path(key).name == key and key not in normalized
                and key not in {".", "..", "__receipt__"} and "\\" not in key, "Invalid or duplicate bundle key")
        require(SHA.fullmatch(item.get("sha256", "")) is not None, "Invalid bundle SHA256")
        require(isinstance(item.get("bytes"), int) and 0 < item["bytes"] <= MAX_BUNDLE_BYTES, "Bundle exceeds 60 MB or is empty")
        require(item.get("mime_type", "application/zip") in {"application/zip", "application/json", "text/html", "text/markdown"}, "Unsupported snapshot MIME")
        local_path = Path(item["local_path"]).resolve(strict=True)
        require(local_path.is_file(), "Bundle path is not a file")
        members = [safe_member(v) for v in item.get("members", [])]
        for member in members:
            require(member["logical_path"] not in all_members, "Duplicate archive member across bundles")
            all_members.add(member["logical_path"])
        job = {"key": key, "local_path": str(local_path), "sha256": item["sha256"], "bytes": item["bytes"],
               "mime_type": item.get("mime_type", "application/zip"), "members": members, "status": "planned"}
        verify_local(job)
        verify_members(job)
        normalized[key] = job
    return snapshot, hashlib.sha256(raw).hexdigest(), normalized


def atomic_write(path, value):
    path = Path(path)
    fd, temporary = tempfile.mkstemp(prefix=path.name + ".", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as output:
            output.write(encoded(value))
            output.flush()
            os.fsync(output.fileno())
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


@contextmanager
def locked_state(path):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.with_suffix(path.suffix + ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        state = json.loads(path.read_text()) if path.exists() else None
        yield state


def initialize(path, plan_path, folder_id):
    require(IDENTIFIER.fullmatch(folder_id), "Invalid Drive folder ID")
    snapshot, digest, jobs = normalize_plan(plan_path)
    with locked_state(path) as existing:
        if existing:
            require(existing["snapshot_id"] == snapshot and existing["plan_sha256"] == digest
                    and existing["folder_id"] == folder_id, "State belongs to a different immutable plan")
            return existing
        state = {"schema": 1, "snapshot_id": snapshot, "plan_sha256": digest, "folder_id": folder_id,
                 "created_utc": now(), "jobs": jobs}
        atomic_write(path, state)
        return state


def job_for(state, key):
    require(state is not None, "Initialize state first")
    require(key in state["jobs"], "Unknown job")
    return state["jobs"][key]


def record(path, action, key, **values):
    with locked_state(path) as state:
        job = job_for(state, key)
        if action == "attempt":
            require(job["status"] in {"planned", "failed"}, "Reconcile existing or uncertain attempt; do not upload twice")
            verify_local(job)
            job.update(status="attempted", attempted_utc=now())
        elif action == "failed":
            require(job["status"] == "attempted", "No unresolved attempt")
            require(values["outcome"] in {"unknown", "definite"}, "Invalid failure outcome")
            job.update(status="unknown" if values["outcome"] == "unknown" else "failed", failed_utc=now())
        elif action == "uploaded":
            require(IDENTIFIER.fullmatch(values["drive_id"]), "Invalid Drive file ID")
            require(job["status"] in {"attempted", "unknown", "uploaded", "verified"}, "Record attempt before returned ID")
            require(not job.get("drive_id") or job["drive_id"] == values["drive_id"], "Immutable Drive ID changed")
            job["drive_id"] = values["drive_id"]
            if job["status"] != "verified":
                job.update(status="uploaded", uploaded_utc=now())
        elif action == "verified":
            require(job.get("drive_id") and job["status"] in {"uploaded", "verified"}, "Persist returned ID before verification")
            require(values["remote_sha256"] == job["sha256"] and values["remote_bytes"] == job["bytes"], "Remote byte hash or size mismatch")
            require(values["parent_id"] == state["folder_id"] and values["remote_name"] == job["key"]
                    and values["remote_mime"] == job["mime_type"], "Remote name, MIME or parent mismatch")
            job.update(status="verified", verified_utc=now(), remote_sha256=values["remote_sha256"],
                       remote_bytes=values["remote_bytes"], parent_id=values["parent_id"])
        else:
            raise ValueError("Unsupported state operation")
        atomic_write(path, state)
        return job


def seal(path, output_path):
    with locked_state(path) as state:
        require(state and all(j["status"] == "verified" for k, j in state["jobs"].items() if k != "__receipt__"), "All bundle readbacks must pass before sealing")
        files = [{k: j[k] for k in ("key", "sha256", "bytes", "mime_type", "drive_id", "parent_id", "members")}
                 for key, j in state["jobs"].items() if key != "__receipt__"]
        receipt = {"schema": 1, "snapshot_id": state["snapshot_id"], "plan_sha256": state["plan_sha256"],
                   "folder_id": state["folder_id"], "verification": "Full raw Drive readback SHA256 and size match every local bundle; member hashes supplied by verified packaging manifest.",
                   "files": files, "member_count": sum(len(j["members"]) for j in files)}
        output = Path(output_path).resolve()
        if output.exists():
            require(output.read_bytes() == encoded(receipt), "Immutable receipt already exists with different bytes")
        else:
            output.parent.mkdir(parents=True, exist_ok=True)
            with output.open("xb") as handle:
                handle.write(encoded(receipt))
                handle.flush()
                os.fsync(handle.fileno())
        job = {"key": output.name, "local_path": str(output), **fingerprint(output), "mime_type": "application/json", "members": [], "status": "planned"}
        existing = state["jobs"].get("__receipt__")
        require(not existing or all(existing[k] == job[k] for k in ("key", "local_path", "sha256", "bytes")), "Sealed receipt changed")
        state["jobs"].setdefault("__receipt__", job)
        atomic_write(path, state)
        return state["jobs"]["__receipt__"]


def current_ready(state):
    require(state and "__receipt__" in state["jobs"] and all(j["status"] == "verified" for j in state["jobs"].values()), "CURRENT blocked until all bundles and sealed receipt pass raw readback")
    return {"current_ready": True, "snapshot_id": state["snapshot_id"], "folder_id": state["folder_id"],
            "receipt_drive_id": state["jobs"]["__receipt__"]["drive_id"], "receipt_sha256": state["jobs"]["__receipt__"]["sha256"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["init", "status", "verify-local", "attempt", "failed", "uploaded", "verified", "seal", "current-ready", "current-verified"])
    parser.add_argument("--state", type=Path, required=True)
    for option in ("plan", "folder-id", "key", "drive-id", "remote-sha256", "parent-id", "remote-name", "remote-mime", "receipt", "local-path", "outcome"):
        parser.add_argument("--" + option)
    parser.add_argument("--remote-bytes", type=int)
    args = parser.parse_args()
    try:
        if args.action == "init":
            result = initialize(args.state, args.plan, args.folder_id)
        elif args.action in {"attempt", "failed", "uploaded", "verified"}:
            result = record(args.state, args.action, args.key, **{k: getattr(args, k) for k in
                            ("drive_id", "remote_sha256", "remote_bytes", "parent_id", "remote_name", "remote_mime", "outcome")})
        elif args.action == "seal":
            result = seal(args.state, args.receipt)
        else:
            with locked_state(args.state) as state:
                require(state is not None, "Initialize state first")
                if args.action == "status":
                    result = {"snapshot_id": state["snapshot_id"], "jobs": len(state["jobs"]),
                              "verified": sum(j["status"] == "verified" for j in state["jobs"].values()),
                              "pending": [{"key": k, "status": j["status"]} for k, j in state["jobs"].items() if j["status"] != "verified"]}
                elif args.action == "verify-local":
                    result = verify_local(job_for(state, args.key))
                else:
                    result = current_ready(state)
                    if args.action == "current-verified":
                        require(IDENTIFIER.fullmatch(args.drive_id or ""), "Invalid CURRENT Drive ID")
                        local = fingerprint(args.local_path)
                        require(local == {"sha256": args.remote_sha256, "bytes": args.remote_bytes}, "CURRENT exact readback mismatch")
                        current_text = Path(args.local_path).read_text()
                        require(result["receipt_drive_id"] in current_text and result["receipt_sha256"] in current_text,
                                "CURRENT must name the sealed receipt Drive ID and SHA256")
                        state["current"] = {"drive_id": args.drive_id, **local, "verified_utc": now()}
                        atomic_write(args.state, state)
                        result = {**result, "current": state["current"]}
        print(json.dumps(result))
    except (ValueError, KeyError, TypeError, OSError, zipfile.BadZipFile) as error:
        # Never persist tool responses, bearer URLs, provider errors or argv.
        parser.exit(2, "Local snapshot guard rejected operation: " + str(error) + "\n")


if __name__ == "__main__":
    main()
