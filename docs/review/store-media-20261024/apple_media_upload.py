#!/usr/bin/env python3
"""Bounded Apple media upload; dry-run unless --execute. No asset deletion.

Uses existing /tmp/ww_release_api.py apple() auth (no new dependencies).
Pass existing set IDs: this tool does not guess display/preview enums, including
Duo, or create sets. Legacy screenshot/preview endpoints are now deprecated;
confirm existing-set support before use. Source: Apple's Uploading Assets to
App Store Connect and PATCH appScreenshotSets/{id}/relationships/appScreenshots.

upload --kind screenshot --set-id ID --file FILE --sha256 HASH --ledger LEDGER
upload --kind preview --set-id ID --file FILE --sha256 HASH --ledger LEDGER
       [--mime-type video/mp4] [--preview-frame-time-code 00:00:01.000]
status --ledger LEDGER
order --set-id ID --ids ID1,ID2,... --ledger LEDGER [--execute]

Add --execute to upload/order only after coordinator review. One invocation does
not poll. Exit 3 means processing/pending; status performs read-only reconciliation.
Keep the same ledger when resuming. Unknown reservation outcomes never re-POST.
No tokens, presigned URLs, or upload headers are printed or saved in the ledger.
Upload operations are retained in owner-only private sidecars outside Git at
~/Library/Application Support/WaddleWarsSecrets/release/media-upload-operations/.
"""
import argparse
import fcntl
import hashlib
import importlib.util
import json
import mimetypes
import os
from pathlib import Path
import re
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.appstoreconnect.apple.com"
KINDS = {"screenshot": ("appScreenshots", "appScreenshotSets", "appScreenshotSet"),
         "preview": ("appPreviews", "appPreviewSets", "appPreviewSet")}
OPERATIONS_DIR = (Path.home() / "Library/Application Support/WaddleWarsSecrets"
                  / "release/media-upload-operations")


class Stop(Exception):
    pass


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def fingerprint(path):
    before = path.stat()
    sha, md5 = hashlib.sha256(), hashlib.md5(usedforsecurity=False)
    with path.open("rb") as stream:
        while chunk := stream.read(1024 * 1024):
            sha.update(chunk)
            md5.update(chunk)
    after = path.stat()
    stamp = lambda s: (s.st_dev, s.st_ino, s.st_size, s.st_mtime_ns, s.st_ctime_ns)
    if stamp(before) != stamp(after) or not after.st_size:
        raise Stop("Source changed while hashing, or is empty")
    return {"sha256": sha.hexdigest(), "md5": md5.hexdigest(), "bytes": after.st_size}


def validate_identity(resource, job):
    attrs = resource.get("attributes", {})
    if (resource.get("type") != job["resource"] or
            attrs.get("fileName") != job["remote_name"] or
            attrs.get("fileSize") != job["bytes"]):
        raise Stop("Remote asset identity differs from ledger")
    checksum = attrs.get("sourceFileChecksum")
    if checksum and checksum.lower() != job["md5"]:
        raise Stop("Remote checksum differs from exact local file")


def summary(resource):
    attrs = resource.get("attributes", {})
    delivery = attrs.get("assetDeliveryState") or {}
    video = attrs.get("videoDeliveryState") or {}
    return {"id": resource["id"], "state": delivery.get("state", "UNKNOWN"),
            "source_md5": attrs.get("sourceFileChecksum"),
            "video_state": video.get("state"),
            "error_codes": [e.get("code") for e in delivery.get("errors", [])],
            "observed_at": int(time.time())}


class Client:
    def __init__(self, helper):
        spec = importlib.util.spec_from_file_location("ww_release_auth", helper)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        self.token = module.apple
        self.http = urllib.request.build_opener(NoRedirect())

    def api(self, path, method="GET", body=None):
        url = path if path.startswith("https://") else API + path
        parsed = urllib.parse.urlsplit(url)
        if parsed.netloc != "api.appstoreconnect.apple.com" or parsed.scheme != "https":
            raise Stop("Refusing credentials outside Apple API origin")
        raw = None if body is None else json.dumps(body).encode()
        # A fresh 10-minute token for every API request; renew once on explicit 401.
        for attempt in range(2):
            request = urllib.request.Request(url, data=raw, method=method,
                headers={"Authorization": "Bearer " + self.token(),
                         "Content-Type": "application/json"})
            try:
                with self.http.open(request, timeout=90) as response:
                    return json.loads(response.read() or b"{}")
            except urllib.error.HTTPError as error:
                if error.code == 401 and attempt == 0:
                    continue
                # Never print response bodies: they may contain signed asset URLs.
                raise Stop(f"Apple API HTTP {error.code}; reconcile ledger before retry") from None
            except (urllib.error.URLError, TimeoutError, OSError):
                raise Stop("Apple API transport outcome unknown; reconcile ledger before retry") from None

    def members(self, set_resource, set_id, resource):
        page = f"/v1/{set_resource}/{set_id}/{resource}"
        result, visited = [], set()
        while page:
            if page in visited:
                raise Stop("Pagination cycle")
            visited.add(page)
            response = self.api(page)
            result.extend(response["data"])
            page = response.get("links", {}).get("next")
        return result

    def put(self, operation, content):
        parsed = urllib.parse.urlsplit(operation["url"])
        if (operation.get("method") != "PUT" or parsed.scheme != "https" or
                not parsed.hostname or parsed.username or parsed.password):
            raise Stop("Unsupported upload operation")
        headers = {h["name"]: h["value"] for h in operation.get("requestHeaders", [])}
        request = urllib.request.Request(operation["url"], data=content, method="PUT", headers=headers)
        # Provided upload headers only; never add App Store Connect JWT to this URL.
        try:
            with self.http.open(request, timeout=180) as response:
                if not 200 <= response.status < 300:
                    raise Stop("Upload part rejected")
                response.read()
        except urllib.error.HTTPError as error:
            raise Stop(f"Upload part HTTP {error.code}; URL/headers withheld") from None
        except (urllib.error.URLError, TimeoutError, OSError):
            raise Stop("Upload part outcome unknown; exact part can resume before commit") from None


class Ledger:
    def __init__(self, path):
        self.path = path
        path.parent.mkdir(parents=True, exist_ok=True)
        self.lock = open(str(path) + ".lock", "a")
        os.chmod(self.lock.name, 0o600)
        try:
            fcntl.flock(self.lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Stop("Another uploader owns this ledger") from None
        self.data = json.loads(path.read_text()) if path.exists() else {"schema": 1, "assets": {}, "orders": {}}
        if self.data.get("schema") != 1:
            raise Stop("Unsupported ledger schema")

    def save(self):
        fd, name = tempfile.mkstemp(prefix=self.path.name + ".", dir=self.path.parent)
        try:
            with os.fdopen(fd, "w") as stream:
                json.dump(self.data, stream, indent=2)
                stream.write("\n")
                stream.flush()
                os.fsync(stream.fileno())
            os.replace(name, self.path)
            directory = os.open(self.path.parent, os.O_RDONLY)
            try:
                os.fsync(directory)
            finally:
                os.close(directory)
        finally:
            if os.path.exists(name):
                os.unlink(name)


def observe(client, ledger, job):
    asset = client.api(f"/v1/{job['resource']}/{job['id']}")["data"]
    validate_identity(asset, job)
    job["observation"] = summary(asset)
    ledger.save()
    if job["observation"]["state"] == "COMPLETE" and job["observation"]["source_md5"] != job["md5"]:
        raise Stop("COMPLETE asset does not confirm expected source MD5")
    return asset


def finish(asset, job):
    state = summary(asset)
    print(json.dumps({"file": job["file"], "sha256": job["sha256"], **state}))
    if state["state"] == "FAILED" or state["video_state"] == "FAILED":
        raise Stop("Asset processing failed; existing assets retained. No automatic replacement.")
    return 0 if state["state"] == "COMPLETE" else 3


def operations_identity(job):
    return {key: job[key] for key in ("id", "resource", "remote_name", "bytes", "sha256", "md5")}


def operations_path(job):
    if not re.fullmatch(r"[A-Za-z0-9-]+", job["id"]):
        raise Stop("Invalid asset ID for private operations sidecar")
    return OPERATIONS_DIR / (job["id"] + ".json")


def save_operations(job, operations):
    if not operations:
        return
    path = operations_path(job)
    if OPERATIONS_DIR.is_symlink() or path.is_symlink():
        raise Stop("Private operations path must not be a symlink")
    OPERATIONS_DIR.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(OPERATIONS_DIR, 0o700)
    fd, name = tempfile.mkstemp(prefix=job["id"] + ".", dir=OPERATIONS_DIR)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w") as stream:
            json.dump({"identity": operations_identity(job), "operations": operations}, stream)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(name, path)
        directory = os.open(OPERATIONS_DIR, os.O_RDONLY)
        try:
            os.fsync(directory)
        finally:
            os.close(directory)
    finally:
        if os.path.exists(name):
            os.unlink(name)


def load_operations(job):
    path = operations_path(job)
    if not path.exists():
        return []
    if path.is_symlink() or path.stat().st_mode & 0o077 or path.stat().st_uid != os.getuid():
        raise Stop("Private operations sidecar requires owner-only 0600 permissions")
    saved = json.loads(path.read_text())
    if saved.get("identity") != operations_identity(job):
        raise Stop("Private operations sidecar identity differs from exact asset/file")
    return saved["operations"]


def upload(args, client, ledger, identity):
    resource, set_resource, relationship = KINDS[args.kind]
    key = hashlib.sha256(json.dumps(identity, sort_keys=True).encode()).hexdigest()
    job = ledger.data["assets"].get(key)
    reservation_operations = []
    if job is None:
        members = client.members(set_resource, args.set_id, resource)
        # Filename embeds the full content hash; collisions are still rejected.
        matches = [x for x in members if x.get("attributes", {}).get("fileName") == identity["remote_name"]]
        if matches:
            raise Stop("Matching remote filename exists without this ledger; reconcile explicitly, do not duplicate")
        job = {**identity, "resource": resource, "phase": "reservation_intent",
               "before_ids": [x["id"] for x in members], "uploaded_parts": []}
        ledger.data["assets"][key] = job
        ledger.save()  # Durable intent precedes non-idempotent POST.
        attrs = {"fileName": job["remote_name"], "fileSize": job["bytes"]}
        if args.kind == "preview":
            attrs["mimeType"] = identity["mime_type"]
            if args.preview_frame_time_code:
                attrs["previewFrameTimeCode"] = args.preview_frame_time_code
        body = {"data": {"type": resource, "attributes": attrs, "relationships": {
            relationship: {"data": {"type": set_resource, "id": args.set_id}}}}}
        asset = client.api(f"/v1/{resource}", "POST", body)["data"]
        job["id"], job["phase"] = asset["id"], "reserved"
        ledger.save()
        validate_identity(asset, job)
        # Apple may omit operations from every subsequent GET, even immediately.
        reservation_operations = asset["attributes"].get("uploadOperations") or []
        save_operations(job, reservation_operations)
    elif not job.get("id"):
        candidates = [x for x in client.members(set_resource, args.set_id, resource)
                      if x["id"] not in job["before_ids"] and
                      x.get("attributes", {}).get("fileName") == job["remote_name"]]
        if len(candidates) != 1:
            raise Stop("Unknown reservation outcome: no unique matching new asset. No POST replay.")
        validate_identity(candidates[0], job)
        job["id"], job["phase"] = candidates[0]["id"], "reservation_reconciled"
        ledger.save()
        reservation_operations = candidates[0]["attributes"].get("uploadOperations") or []
        save_operations(job, reservation_operations)
    asset = observe(client, ledger, job)
    state = job["observation"]["state"]
    if state != "AWAITING_UPLOAD":
        return finish(asset, job)
    if job["phase"] in ("commit_intent", "committed"):
        raise Stop("Commit outcome unresolved: server still AWAITING_UPLOAD. Do not replay blindly.")
    observed_operations = asset["attributes"].get("uploadOperations") or []
    operations = reservation_operations or observed_operations or load_operations(job)
    if observed_operations and not reservation_operations:
        save_operations(job, observed_operations)
    if not operations:
        raise Stop("Upload operations unavailable in reservation, GET and private sidecar; no new reservation or retry")
    ranges = sorted((x.get("offset"), x.get("length")) for x in operations)
    cursor = 0
    for offset, length in ranges:
        if type(offset) is not int or type(length) is not int or offset != cursor or length <= 0:
            raise Stop("Upload byte ranges contain gaps, overlaps, or invalid lengths")
        cursor += length
    if cursor != job["bytes"]:
        raise Stop("Upload operations do not cover the exact file")
    with Path(job["file"]).open("rb") as stream:
        for operation in operations:
            offset, length = operation["offset"], operation["length"]
            stream.seek(offset)
            content = stream.read(length)
            if len(content) != length:
                raise Stop("Short read: source file changed")
            part = {"offset": offset, "length": length, "sha256": hashlib.sha256(content).hexdigest()}
            if part in job["uploaded_parts"]:
                continue
            client.put(operation, content)
            job["uploaded_parts"].append(part)
            job["phase"] = "uploading"
            ledger.save()
    if fingerprint(Path(job["file"])) != {k: job[k] for k in ("sha256", "md5", "bytes")}:
        raise Stop("Source changed during upload; not committing")
    job["phase"] = "commit_intent"
    ledger.save()
    client.api(f"/v1/{resource}/{job['id']}", "PATCH", {"data": {
        "type": resource, "id": job["id"], "attributes": {
            "uploaded": True, "sourceFileChecksum": job["md5"]}}})
    job["phase"] = "committed"
    ledger.save()
    return finish(observe(client, ledger, job), job)


def order(args, client, ledger):
    desired = args.ids.split(",")
    members = client.members("appScreenshotSets", args.set_id, "appScreenshots")
    current = [x["id"] for x in members]
    if len(desired) != len(set(desired)) or set(desired) != set(current):
        raise Stop("Order must include every existing screenshot exactly once; removal prohibited")
    if any(summary(x)["state"] != "COMPLETE" for x in members):
        raise Stop("Every screenshot must be COMPLETE before reorder")
    for job in ledger.data["assets"].values():
        if job.get("id") in desired:
            match = next(x for x in members if x["id"] == job["id"])
            validate_identity(match, job)
            if summary(match)["source_md5"] != job["md5"]:
                raise Stop("New screenshot MD5 not confirmed before reorder")
    job = ledger.data["orders"].get(args.set_id)
    if job and job["desired"] != desired:
        raise Stop("Ledger already binds a different order; review before a new operation")
    if current != desired:
        if job and current != job["before"]:
            raise Stop("Screenshot order drifted since intent; no overwrite")
        job = {"before": current, "desired": desired, "phase": "intent"}
        ledger.data["orders"][args.set_id] = job
        ledger.save()
        client.api(f"/v1/appScreenshotSets/{args.set_id}/relationships/appScreenshots", "PATCH",
                   {"data": [{"type": "appScreenshots", "id": x} for x in desired]})
        current = [x["id"] for x in client.members("appScreenshotSets", args.set_id, "appScreenshots")]
        if current != desired:
            raise Stop("Reorder readback differs; preserve ledger for reconciliation")
    ledger.data["orders"][args.set_id] = {"before": job["before"] if job else current,
                                            "desired": desired, "phase": "verified"}
    ledger.save()
    print(json.dumps({"set_id": args.set_id, "order": desired, "verified": True}))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--auth-helper", default="/tmp/ww_release_api.py")
    sub = parser.add_subparsers(dest="command", required=True)
    up = sub.add_parser("upload")
    up.add_argument("--kind", choices=KINDS, required=True)
    up.add_argument("--set-id", required=True)
    up.add_argument("--file", type=Path, required=True)
    up.add_argument("--sha256", required=True)
    up.add_argument("--mime-type")
    up.add_argument("--preview-frame-time-code")
    up.add_argument("--execute", action="store_true")
    ordering = sub.add_parser("order")
    ordering.add_argument("--set-id", required=True)
    ordering.add_argument("--ids", required=True, help="All existing screenshot IDs, comma-separated")
    ordering.add_argument("--execute", action="store_true")
    status = sub.add_parser("status")
    for child in (up, ordering, status):
        child.add_argument("--ledger", type=Path, required=True)
    args = parser.parse_args()
    if args.command != "status" and not re.fullmatch(r"[A-Za-z0-9-]+", args.set_id):
        raise Stop("Invalid set ID")
    identity = None
    if args.command == "upload":
        file = args.file.resolve(strict=True)
        identity = fingerprint(file)
        if not re.fullmatch(r"[0-9a-fA-F]{64}", args.sha256) or identity["sha256"] != args.sha256.lower():
            raise Stop("Exact source SHA256 mismatch")
        mime = args.mime_type or mimetypes.guess_type(file.name)[0]
        if args.kind == "preview" and mime not in ("video/mp4", "video/quicktime"):
            raise Stop("Preview requires explicit supported video MIME type")
        stem = re.sub(r"[^A-Za-z0-9_-]", "_", file.stem)[:40]
        identity.update({"file": str(file), "kind": args.kind, "set_id": args.set_id,
                         "remote_name": f"{stem}-{identity['sha256']}{file.suffix.lower()}",
                         "mime_type": mime, "preview_frame_time_code": args.preview_frame_time_code})
    if args.command != "status" and not args.execute:
        print(json.dumps({"dry_run": True, "command": args.command, "identity": identity,
                          "set_id": args.set_id, "old_assets_preserved": True}))
        return 0
    if args.command == "status" and not args.ledger.exists():
        raise Stop("Ledger missing")
    ledger = Ledger(args.ledger.resolve())
    client = Client(args.auth_helper)
    if args.command == "upload":
        return upload(args, client, ledger, identity)
    if args.command == "order":
        return order(args, client, ledger)
    pending = False
    for job in ledger.data["assets"].values():
        if not job.get("id"):
            print(json.dumps({"file": job["file"], "state": "reservation_outcome_unknown"}))
            pending = True
        else:
            pending |= finish(observe(client, ledger, job), job) != 0
    return 3 if pending else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (Stop, OSError, ValueError, KeyError) as error:
        # Generic unexpected I/O/parse errors can contain sensitive URLs; redact them.
        print(json.dumps({"error": str(error) if isinstance(error, Stop) else type(error).__name__}), file=sys.stderr)
        sys.exit(2)
