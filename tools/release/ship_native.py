#!/usr/bin/env python3
"""Reusable parameterized native build, verification, upload, and store-submission runner."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import re
import struct
import subprocess
import sys
import time
import zipfile

ROOT = Path(__file__).resolve().parents[2]
RELEASE_DIR = Path(__file__).resolve().parent
SUPPORT = Path.home() / "Library/Application Support"
SECRETS = SUPPORT / "WaddleWarsSecrets/release"
DEFAULT_GRADLE_CACHE = SUPPORT / "WaddleWarsGradleCache"
DEFAULT_GODOT = Path("/Applications/Godot.app/Contents/MacOS/Godot")
DEFAULT_JDK = Path("/Applications/Android Studio.app/Contents/jbr/Contents/Home")
DEFAULT_SDK = Path.home() / "Library/Android/sdk"
DEFAULT_BUNDLETOOL = SUPPORT / "WaddleWarsBuildTools.8QEveb/bundletool-all-1.18.3.jar"
DEFAULT_IOS_TEMPLATE = SUPPORT / "WaddleWarsPreservedReleases/ios53/ios-template.zip"
DEFAULT_IOS_TEMPLATE_SHA256 = "de4e035c66485ec8526ef6d90ce97bd041e217b771614c3569ff0a54c9ac8ba5"
DEFAULT_TEAM_ID = "V8MBW2V2C2"
DEFAULT_CERT_SHA1 = "FDD4551BC510B9A31794CDA660864E324B883712"
DEFAULT_CERT_SHA256 = "7ad1acf0fafea0b8988ef21250f3b5ed8e688032b0eda42b75075542bad33ebc"
DEFAULT_PROFILE = SUPPORT / "WaddleWarsLaunchCandidates/ios-signing-profile-20261009-siwa/Waddle_Wars_App_Store.mobileprovision"
DEFAULT_PROFILE_SHA256 = "61edda12bfb12d0c47dd186dd7a5a1e13dc2d8fd6777715af074d95a5cdf42b2"
DEFAULT_CMS_HELPER = SUPPORT / "WaddleWarsLaunchCandidates/ios-signing-profile-20261009-siwa/verify_ios_profile_cms"
DEFAULT_CMS_HELPER_SHA256 = "c8402668603f0a2d48d8a0de418bed7af7017d6a807dbaa0404b5882b3ca246f"
DEFAULT_XCODEBUILD = Path("/usr/bin/xcodebuild")


def now_utc() -> str:
    return datetime.now(timezone.utc).isoformat()


def read_json(path: Path) -> dict:
    return json.loads(path.read_text())


def write_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(payload, indent=2) + "\n")
    tmp.replace(path)


def sha256_file(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def load_store_api():
    api_path = ROOT / "docs/review/native12-release/store_api.py"
    spec = importlib.util.spec_from_file_location("waddle_store_api", api_path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _read_pck_settings(stream) -> bytes:
    header = stream.read(40)
    if struct.unpack_from("<6I", header) != (0x43504447, 4, 4, 7, 1, 2):
        raise ValueError("Unexpected Godot pack or unsupported flags")
    base, directory = struct.unpack_from("<QQ", header, 24)
    stream.seek(directory)
    count, = struct.unpack("<I", stream.read(4))
    matches = []
    for _ in range(count):
        size, = struct.unpack("<I", stream.read(4))
        name = stream.read(size).rstrip(b"\x00")
        offset, length = struct.unpack("<QQ", stream.read(16))
        digest = stream.read(16)
        flags, = struct.unpack("<I", stream.read(4))
        if name == b"project.binary":
            matches.append((offset, length, digest, flags))
    (offset, length, digest, flags), = matches
    if flags or not 0 < length < 1024 * 1024:
        raise ValueError("Unexpected project settings record in game pack")
    stream.seek(base + offset)
    data = stream.read(length)
    if hashlib.md5(data).digest() != digest:
        raise ValueError("Pack settings checksum mismatch")
    return data


def decode_project_settings(data: bytes) -> dict[str, bytes]:
    if data[:4] != b"ECFG":
        raise ValueError("Unexpected Godot settings format")
    position = 8
    result: dict[str, bytes] = {}

    def field() -> bytes:
        nonlocal position
        length, = struct.unpack_from("<I", data, position)
        position += 4
        value = data[position:position + length]
        position += length
        return value

    for _ in range(struct.unpack_from("<I", data, 4)[0]):
        name = field().decode()
        if name in result:
            raise ValueError("Duplicate setting in packaged project.binary")
        result[name] = field()
    if position != len(data):
        raise ValueError("Trailing or incomplete packaged project.binary")
    return result


def verify_ios_no_tenjin(ipa_path: Path, version: str, build: int) -> dict:
    with zipfile.ZipFile(ipa_path) as archive:
        pck_name, = (n for n in archive.namelist() if n.endswith(".app/waddlewars.pck"))
        plist_name = pck_name.rsplit("/", 1)[0] + "/Info.plist"
        with archive.open(pck_name) as pack:
            raw_settings = _read_pck_settings(pack)
        info = plistlib.loads(archive.read(plist_name))
    if info.get("CFBundleShortVersionString") != version or info.get("CFBundleVersion") != str(build):
        raise ValueError(f"Unexpected iOS bundle version/build in Info.plist: {info.get('CFBundleShortVersionString')} ({info.get('CFBundleVersion')})")
    if "NSUserTrackingUsageDescription" in info:
        raise ValueError("NSUserTrackingUsageDescription unexpectedly present in non-Tenjin IPA")
    decoded = decode_project_settings(raw_settings)
    tenjin_keys = sorted(k for k in decoded if k.startswith("attribution/tenjin_"))
    if tenjin_keys:
        raise ValueError(f"Unexpected Tenjin settings in packaged iOS project.binary: {tenjin_keys}")
    return {
        "bundle_id": info.get("CFBundleIdentifier"),
        "version": version,
        "build": build,
        "tracking_usage_absent": True,
        "tenjin_settings_absent": True,
        "packaged_settings_sha256": hashlib.sha256(raw_settings).hexdigest(),
    }


def verify_android_no_tenjin(aab_path: Path, verification_receipt: dict) -> dict:
    if verification_receipt.get("ad_id_permission_present"):
        raise ValueError("Android AD_ID permission unexpectedly present in non-Tenjin AAB")
    with zipfile.ZipFile(aab_path) as archive:
        entry, = (n for n in archive.namelist() if n.endswith("/assets/project.binary"))
        raw_settings = archive.read(entry)
    decoded = decode_project_settings(raw_settings)
    tenjin_keys = sorted(k for k in decoded if k.startswith("attribution/tenjin_"))
    if tenjin_keys:
        raise ValueError(f"Unexpected Tenjin settings in packaged Android project.binary: {tenjin_keys}")
    return {
        "ad_id_permission_absent": True,
        "tenjin_settings_absent": True,
        "packaged_settings_sha256": hashlib.sha256(raw_settings).hexdigest(),
    }


def _run_timed(cmd: list[str], *, log_path: Path | None = None, cwd: Path = ROOT) -> float:
    t0 = time.monotonic()
    if log_path is not None:
        log_path.parent.mkdir(parents=True, exist_ok=True)
        with log_path.open("xb") as log:
            res = subprocess.run(cmd, cwd=cwd, stdout=log, stderr=subprocess.STDOUT,
                                 env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"})
    else:
        res = subprocess.run(cmd, cwd=cwd, env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"})
    if res.returncode != 0:
        raise RuntimeError(f"Command failed (exit {res.returncode}): {' '.join(cmd[:3])}")
    return round(time.monotonic() - t0, 2)


def cmd_preflight(args: argparse.Namespace) -> int:
    sys.path.insert(0, str(RELEASE_DIR))
    from native_release import runtime_files, sha256
    files = {str(p.relative_to(ROOT)): sha256(p) for p in runtime_files(ROOT)}
    source_sha = hashlib.sha256(json.dumps(files, sort_keys=True).encode()).hexdigest()

    ios_pre = json.loads(subprocess.check_output([
        sys.executable, str(RELEASE_DIR / "signing_preflight.py"), "--identity-sha1", DEFAULT_CERT_SHA1
    ], env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"}, text=True))
    android_pre = json.loads(subprocess.check_output([
        sys.executable, str(RELEASE_DIR / "android_signing_preflight.py")
    ], env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"}, text=True))

    api = load_store_api()
    apple_builds = api.apple_api(f"/v1/builds?filter[app]={api.APPLE_APP}&filter[version]={args.build}")["data"]
    apple_versions = api.apple_api(f"/v1/apps/{api.APPLE_APP}/appStoreVersions?filter[platform]=IOS&filter[versionString]={args.version}")["data"]
    play_releases = api.google_api(f"/androidpublisher/v3/applications/{api.PACKAGE}/tracks/production/releases").get("releases", [])
    play_has_build = any(str(a.get("versionCode")) == str(args.build) for r in play_releases for a in r.get("activeArtifacts", []))

    result = {
        "checked_utc": now_utc(),
        "version": args.version,
        "build": args.build,
        "source_sha256": source_sha,
        "runtime_file_count": len(files),
        "ios_signing": ios_pre,
        "android_signing": android_pre,
        "apple_build_absent": len(apple_builds) == 0,
        "apple_version_exists": len(apple_versions) > 0,
        "play_build_absent": not play_has_build,
    }
    if not (ios_pre.get("ready_for_codesign") and android_pre.get("ready_for_password_read")
            and result["apple_build_absent"] and result["play_build_absent"]):
        raise RuntimeError("Preflight check failed: " + json.dumps(result))
    write_json(args.receipt_dir / "preflight.json", result)
    print(json.dumps(result, indent=2))
    return 0


def cmd_build_ios(args: argparse.Namespace) -> int:
    run_dir = args.run_dir
    if os.environ.get("WADDLE_BATCH_CURRENT") != str(run_dir):
        raise ValueError("build-ios must run inside build_batch.py run with WADDLE_BATCH_CURRENT == run-dir")
    run_dir.mkdir(parents=True, mode=0o700, exist_ok=True)
    candidate = run_dir / "candidate"
    archive = run_dir / "archive"
    logs = run_dir / "logs"
    logs.mkdir(mode=0o700, exist_ok=True)
    archive.mkdir(mode=0o700, exist_ok=True)
    archive.chmod(0o700)

    sys.path.insert(0, str(RELEASE_DIR))
    from native_release import runtime_files, sha256
    files = {str(p.relative_to(ROOT)): sha256(p) for p in runtime_files(ROOT)}
    source_sha = hashlib.sha256(json.dumps(files, sort_keys=True).encode()).hexdigest()

    timings: dict[str, float] = {}
    t_total = time.monotonic()

    timings["prepare_s"] = _run_timed([
        sys.executable, str(RELEASE_DIR / "native_release.py"), "prepare", "ios", str(candidate),
        "--source", str(ROOT), "--version", args.version, "--build-number", str(args.build),
        "--leaderboard-environment", "production", "--team-id", DEFAULT_TEAM_ID,
        "--ios-template", str(DEFAULT_IOS_TEMPLATE), "--ios-template-sha256", DEFAULT_IOS_TEMPLATE_SHA256,
    ], log_path=logs / "prepare.log")

    export_cmd = [
        sys.executable, str(RELEASE_DIR / "build_native.py"), str(candidate),
        "--godot", str(args.godot), "--leaderboard-environment", "production",
    ]
    for origin in args.seed_imports_from or ():
        export_cmd.extend(["--seed-imports-from", str(origin)])
    timings["export_s"] = _run_timed(export_cmd, log_path=logs / "export-runner.log")

    export_receipt = read_json(candidate / "receipt.json")
    timings["archive_s"] = _run_timed([
        sys.executable, str(RELEASE_DIR / "build_ios_distribution.py"), "archive",
        str(candidate), str(archive),
        "--receipt-sha256", sha256_file(candidate / "receipt.json"),
        "--source-sha256", source_sha,
        "--team-id", DEFAULT_TEAM_ID,
        "--certificate-sha1", DEFAULT_CERT_SHA1,
        "--certificate-sha256", DEFAULT_CERT_SHA256,
        "--profile-sha256", DEFAULT_PROFILE_SHA256,
        "--installed-profile", str(DEFAULT_PROFILE),
        "--cms-helper", str(DEFAULT_CMS_HELPER),
        "--cms-helper-sha256", DEFAULT_CMS_HELPER_SHA256,
        "--xcodebuild", str(DEFAULT_XCODEBUILD),
    ], log_path=logs / "archive.log")

    timings["ipa_s"] = _run_timed([
        sys.executable, str(RELEASE_DIR / "build_ios_distribution.py"), "ipa",
        str(archive),
        "--archive-receipt-sha256", sha256_file(archive / "archive-verification-receipt.json"),
        "--cms-helper", str(DEFAULT_CMS_HELPER),
        "--cms-helper-sha256", DEFAULT_CMS_HELPER_SHA256,
        "--xcodebuild", str(DEFAULT_XCODEBUILD),
    ], log_path=logs / "ipa.log")
    timings["total_s"] = round(time.monotonic() - t_total, 2)

    ipa_ver = read_json(archive / "ipa-verification-receipt.json")
    artifact = archive / "ipa-export/waddlewars.ipa"
    if ipa_ver.get("state") != "ipa_verified" or sha256_file(artifact) != ipa_ver.get("ipa_sha256"):
        raise RuntimeError("iOS IPA verification mismatch")
    no_tenjin = verify_ios_no_tenjin(artifact, args.version, args.build)

    output = {
        "status": "signed_locally_verified",
        "platform": "ios",
        "version": args.version,
        "build": args.build,
        "source_sha256": source_sha,
        "runtime_files": len(files),
        "artifact": str(artifact),
        "bytes": artifact.stat().st_size,
        "sha256": ipa_ver["ipa_sha256"],
        "warm_import_seed": export_receipt.get("warm_import_seed"),
        "non_tenjin_verification": no_tenjin,
        "timings": timings,
        "store_upload": False,
        "checked_utc": now_utc(),
    }
    write_json(args.receipt_dir / "ios-verified.json", output)
    print(json.dumps(output, indent=2))
    return 0


def cmd_build_android(args: argparse.Namespace) -> int:
    run_dir = args.run_dir
    if os.environ.get("WADDLE_BATCH_CURRENT") != str(run_dir):
        raise ValueError("build-android must run inside build_batch.py run with WADDLE_BATCH_CURRENT == run-dir")

    sys.path.insert(0, str(RELEASE_DIR))
    from native_release import runtime_files, sha256
    files = {str(p.relative_to(ROOT)): sha256(p) for p in runtime_files(ROOT)}
    source_sha = hashlib.sha256(json.dumps(files, sort_keys=True).encode()).hexdigest()

    resolved_python = str(Path(sys.executable).resolve())
    cmd = [
        resolved_python, "-I", str(RELEASE_DIR / "android_upload_signing.py"), "build", str(run_dir),
        "--jdk", str(args.jdk), "--bundletool", str(args.bundletool),
        "--godot", str(args.godot), "--android-sdk", str(args.android_sdk),
        "--python", resolved_python, "--version", args.version, "--build-number", str(args.build),
        "--leaderboard-environment", "production",
        "--gradle-cache", str(args.gradle_cache),
        "--gradle-workers", str(args.gradle_workers),
    ]
    if args.gradle_parallel:
        cmd.append("--gradle-parallel")
    for origin in args.seed_imports_from or ():
        cmd.extend(["--seed-imports-from", str(origin)])

    t0 = time.monotonic()
    res = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True,
                         env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"})
    total_s = round(time.monotonic() - t0, 2)
    if res.returncode != 0:
        raise RuntimeError(f"Android build failed: {res.stderr.strip()}")

    state = read_json(run_dir / "receipt.json")
    if state.get("state") != "android_upload_artifact_verified_offline" or state.get("source_sha256") != source_sha:
        raise RuntimeError("Android verification receipt state or source hash mismatch")
    aab = run_dir / state["artifact"]["path"]
    if sha256_file(aab) != state["artifact"]["sha256"]:
        raise RuntimeError("Signed AAB hash mismatch")
    no_tenjin = verify_android_no_tenjin(aab, state.get("android_release_verification", {}))

    output = {
        "status": "signed_locally_verified",
        "platform": "android",
        "version": args.version,
        "build": args.build,
        "source_sha256": source_sha,
        "runtime_files": len(files),
        "artifact": str(aab),
        "bytes": aab.stat().st_size,
        "sha256": state["artifact"]["sha256"],
        "upload_certificate_sha256": state["upload_certificate_sha256"],
        "gradle_user_home": state.get("gradle_user_home"),
        "warm_import_seed": state.get("warm_import_seed"),
        "non_tenjin_verification": no_tenjin,
        "timings": {"total_s": total_s},
        "store_upload": False,
        "checked_utc": now_utc(),
    }
    write_json(args.receipt_dir / "android-verified.json", output)
    print(json.dumps(output, indent=2))
    return 0


def _read_apple_build(api, build_str: str) -> dict | None:
    response = api.apple_api(f"/v1/builds?filter[app]={api.APPLE_APP}&filter[version]={build_str}&include=preReleaseVersion")
    builds = response["data"]
    if not builds:
        return None
    build, = builds
    attrs = build["attributes"]
    return {
        "id": build["id"],
        "build": build_str,
        "state": attrs["processingState"],
        "non_exempt_encryption": attrs.get("usesNonExemptEncryption"),
        "uploaded_date": attrs.get("uploadedDate"),
    }


def cmd_upload_ios(args: argparse.Namespace) -> int:
    verified = read_json(args.receipt_dir / "ios-verified.json")
    artifact = Path(verified["artifact"])
    if verified["version"] != args.version or verified["build"] != args.build or sha256_file(artifact) != verified["sha256"]:
        raise RuntimeError("iOS verified artifact mismatch")
    api = load_store_api()
    keys = read_json(SECRETS / "apple-release.json")
    args.receipt_dir.mkdir(parents=True, exist_ok=True)
    upload_receipt_path = args.receipt_dir / "ios-upload.json"

    t0 = time.monotonic()
    existing = _read_apple_build(api, str(args.build))
    if not existing and not upload_receipt_path.exists():
        log_path = args.receipt_dir / "apple-transport.log"
        cmd = [
            "xcrun", "altool", "--upload-app", "--type", "ios", "--file", str(artifact),
            "--apiKey", keys["key_id"], "--apiIssuer", keys["issuer_id"],
        ]
        env = {**os.environ, "API_PRIVATE_KEYS_DIR": str(Path(keys["key_filepath"]).parent)}
        with log_path.open("xb") as log:
            ret = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, env=env)
        write_json(upload_receipt_path, {
            "status": "transport_accepted" if ret.returncode == 0 else "transport_requires_reconciliation",
            "return_code": ret.returncode,
            "version": args.version,
            "build": args.build,
            "sha256": verified["sha256"],
            "checked_utc": now_utc(),
        })
        if ret.returncode != 0:
            raise RuntimeError(f"altool upload failed with exit {ret.returncode}")

    deadline = time.monotonic() + args.poll_timeout_s
    apple_build = _read_apple_build(api, str(args.build))
    while (not apple_build or apple_build["state"] == "PROCESSING") and time.monotonic() < deadline:
        time.sleep(10)
        apple_build = _read_apple_build(api, str(args.build))
    if not apple_build or apple_build["state"] != "VALID" or apple_build["non_exempt_encryption"] is not False:
        raise RuntimeError(f"Apple build not ready/valid: {apple_build}")

    versions = api.apple_api(f"/v1/apps/{api.APPLE_APP}/appStoreVersions?filter[platform]=IOS&filter[versionString]={args.version}")["data"]
    if versions:
        version_obj = versions[0]
    else:
        version_obj = api.apple_api("/v1/appStoreVersions", "POST", {
            "data": {
                "type": "appStoreVersions",
                "attributes": {"platform": "IOS", "versionString": args.version, "releaseType": "AFTER_APPROVAL"},
                "relationships": {"app": {"data": {"type": "apps", "id": api.APPLE_APP}}},
            }
        })["data"]
    version_id = version_obj["id"]
    path = f"/v1/appStoreVersions/{version_id}?include=build"
    version = api.apple_api(path)["data"]
    if version["attributes"]["appStoreState"] != "PREPARE_FOR_SUBMISSION":
        raise RuntimeError(f"Unexpected version state: {version['attributes']['appStoreState']}")
    if version["attributes"].get("releaseType") != "AFTER_APPROVAL":
        api.apple_api(f"/v1/appStoreVersions/{version_id}", "PATCH", {
            "data": {"type": "appStoreVersions", "id": version_id, "attributes": {"releaseType": "AFTER_APPROVAL"}}
        })
    linked_id = (version["relationships"]["build"].get("data") or {}).get("id")
    if linked_id != apple_build["id"]:
        api.apple_api(f"/v1/appStoreVersions/{version_id}/relationships/build", "PATCH", {
            "data": {"type": "builds", "id": apple_build["id"]}
        })
    confirmed = api.apple_api(path)["data"]
    if (confirmed["relationships"]["build"].get("data") or {}).get("id") != apple_build["id"]:
        raise RuntimeError("Failed linking Apple build to version")

    linked_receipt = {
        "status": "valid_signed_build_linked",
        "version": args.version,
        "build": args.build,
        "version_id": version_id,
        "version_state": confirmed["attributes"]["appStoreState"],
        "release_type": confirmed["attributes"]["releaseType"],
        "apple_build": apple_build,
        "sha256": verified["sha256"],
        "elapsed_s": round(time.monotonic() - t0, 2),
        "checked_utc": now_utc(),
    }
    write_json(args.receipt_dir / "ios-build-linked.json", linked_receipt)
    print(json.dumps(linked_receipt, indent=2))
    return 0


def cmd_submit_ios(args: argparse.Namespace) -> int:
    linked = read_json(args.receipt_dir / "ios-build-linked.json")
    api = load_store_api()
    version_id = linked["version_id"]

    loc, = (e for e in api.apple_api(f"/v1/appStoreVersions/{version_id}/appStoreVersionLocalizations")["data"]
            if e["attributes"]["locale"] == "en-US")
    api.apple_api(f"/v1/appStoreVersionLocalizations/{loc['id']}", "PATCH", {
        "data": {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {"whatsNew": args.whats_new}}
    })
    detail = api.apple_api(f"/v1/appStoreVersions/{version_id}/appStoreReviewDetail")["data"]
    api.apple_api(f"/v1/appStoreReviewDetails/{detail['id']}", "PATCH", {
        "data": {"type": "appStoreReviewDetails", "id": detail["id"], "attributes": {"notes": args.review_notes}}
    })

    def item_records(rid: str) -> list[dict]:
        return api.apple_api(f"/v1/reviewSubmissions/{rid}/items?include=appStoreVersion&limit=100")["data"]

    def matches_version(records: list[dict]) -> bool:
        return len(records) == 1 and (records[0]["relationships"].get("appStoreVersion", {}).get("data") or {}).get("id") == version_id

    current = api.apple_api(f"/v1/apps/{api.APPLE_APP}/reviewSubmissions?limit=100")["data"]
    drafts = [z for z in current if z["attributes"]["platform"] == "IOS"
              and z["attributes"]["state"] in ("READY_FOR_REVIEW", "WAITING_FOR_REVIEW", "IN_REVIEW", "UNRESOLVED_ISSUES", "CANCELING", "COMPLETING")]
    matching = [d for d in drafts if matches_version(item_records(d["id"]))]
    if matching:
        rid = matching[0]["id"]
    else:
        if drafts:
            raise RuntimeError("Competing active iOS review submission exists")
        created = api.apple_api("/v1/reviewSubmissions", "POST", {
            "data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                     "relationships": {"app": {"data": {"type": "apps", "id": api.APPLE_APP}}}}
        })
        rid = created["data"]["id"]
    if not item_records(rid):
        api.apple_api("/v1/reviewSubmissionItems", "POST", {
            "data": {
                "type": "reviewSubmissionItems",
                "relationships": {
                    "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": rid}},
                    "appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}},
                },
            }
        })
    review = api.apple_api(f"/v1/reviewSubmissions/{rid}")["data"]
    if review["attributes"]["state"] == "READY_FOR_REVIEW":
        api.apple_api(f"/v1/reviewSubmissions/{rid}", "PATCH", {
            "data": {"type": "reviewSubmissions", "id": rid, "attributes": {"submitted": True}}
        })
    review = api.apple_api(f"/v1/reviewSubmissions/{rid}")["data"]
    version = api.apple_api(f"/v1/appStoreVersions/{version_id}")["data"]
    receipt = {
        "submitted": review["attributes"]["state"] in ("WAITING_FOR_REVIEW", "IN_REVIEW", "COMPLETE"),
        "review_id": rid,
        "version_id": version_id,
        "version": args.version,
        "build": args.build,
        "state": review["attributes"]["state"],
        "version_state": version["attributes"]["appStoreState"],
        "release_type": version["attributes"]["releaseType"],
        "sha256": linked["sha256"],
        "checked_utc": now_utc(),
    }
    write_json(args.receipt_dir / "ios-submission.json", receipt)
    if not receipt["submitted"]:
        raise RuntimeError(f"Unexpected Apple review state: {receipt['state']}")
    print(json.dumps(receipt, indent=2))
    return 0


def _play_edit(api, receipt_dir: Path, create: bool) -> str:
    base = f"/androidpublisher/v3/applications/{api.PACKAGE}"
    edit_path = receipt_dir / "android-edit.json"
    if edit_path.exists():
        edit_id = read_json(edit_path)["id"]
        api.google_api(f"{base}/edits/{edit_id}")
        return f"{base}/edits/{edit_id}"
    if not create:
        raise RuntimeError("upload-android must precede commit-android")
    edit = api.google_api(f"{base}/edits", "POST", {})
    write_json(edit_path, edit)
    return f"{base}/edits/{edit['id']}"


def cmd_upload_android(args: argparse.Namespace) -> int:
    verified = read_json(args.receipt_dir / "android-verified.json")
    artifact = Path(verified["artifact"])
    if verified["version"] != args.version or verified["build"] != args.build or sha256_file(artifact) != verified["sha256"]:
        raise RuntimeError("Android verified artifact mismatch")
    api = load_store_api()
    edit = _play_edit(api, args.receipt_dir, create=True)
    bundles = api.google_api(edit + "/bundles").get("bundles", [])
    attached = [b for b in bundles if str(b["versionCode"]) == str(args.build)]
    if attached:
        res = attached[0]
    else:
        res = api.google_api("/upload" + edit + "/bundles?uploadType=media", "POST", artifact.read_bytes(),
                             content_type="application/octet-stream", timeout=900)
    if str(res["versionCode"]) != str(args.build) or res["sha256"] != verified["sha256"]:
        raise RuntimeError("Google Play bundle hash/version mismatch")
    receipt = {
        "version": args.version,
        "build": args.build,
        "sha256": verified["sha256"],
        "uploaded_utc": now_utc(),
    }
    write_json(args.receipt_dir / "android-upload.json", receipt)
    print(json.dumps(receipt, indent=2))
    return 0


def cmd_commit_android(args: argparse.Namespace) -> int:
    verified = read_json(args.receipt_dir / "android-verified.json")
    upload = read_json(args.receipt_dir / "android-upload.json")
    if upload["sha256"] != verified["sha256"] or upload["build"] != args.build:
        raise RuntimeError("Missing matching android-upload readback")
    api = load_store_api()
    edit = _play_edit(api, args.receipt_dir, create=False)
    desired = {
        "name": f"{args.version} ({args.build})",
        "versionCodes": [str(args.build)],
        "status": "completed",
        "releaseNotes": [{"language": "en-US", "text": args.whats_new}],
    }
    api.google_api(edit + "/tracks/production", "PUT", {"track": "production", "releases": [desired]})
    api.google_api(edit + ":validate", "POST")
    committed = api.google_api(edit + ":commit?changesNotSentForReview=false", "POST")
    live = api.google_api(f"/androidpublisher/v3/applications/{api.PACKAGE}/tracks/production/releases")
    receipt = {
        "result": committed,
        "live_releases": live.get("releases", []),
        "version": args.version,
        "build": args.build,
        "sha256": verified["sha256"],
        "submitted_utc": now_utc(),
    }
    write_json(args.receipt_dir / "android-submitted.json", receipt)
    print(json.dumps(receipt, indent=2))
    return 0


def cmd_revert_play_data_safety(args: argparse.Namespace) -> int:
    raw = args.csv.read_bytes()
    if hashlib.sha256(raw).hexdigest() != args.expected_sha256.lower():
        raise ValueError("Data Safety CSV hash mismatch")
    api = load_store_api()
    resp = api.google_api(
        f"/androidpublisher/v3/applications/{api.PACKAGE}/dataSafety",
        method="POST",
        body={"safetyLabels": raw.decode()},
    )
    receipt = {
        "utc": now_utc(),
        "csv": str(args.csv),
        "sha256": args.expected_sha256.lower(),
        "api_response": resp,
    }
    write_json(args.receipt_dir / "play-data-safety-reverted.json", receipt)
    print(json.dumps(receipt, indent=2))
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("preflight")
    p.add_argument("--version", required=True)
    p.add_argument("--build", type=int, required=True)
    p.add_argument("--receipt-dir", type=Path, required=True)

    p = sub.add_parser("build-ios")
    p.add_argument("--version", required=True)
    p.add_argument("--build", type=int, required=True)
    p.add_argument("--run-dir", type=Path, required=True)
    p.add_argument("--receipt-dir", type=Path, required=True)
    p.add_argument("--godot", type=Path, default=DEFAULT_GODOT)
    p.add_argument("--seed-imports-from", action="append", type=Path, default=None)

    p = sub.add_parser("build-android")
    p.add_argument("--version", required=True)
    p.add_argument("--build", type=int, required=True)
    p.add_argument("--run-dir", type=Path, required=True)
    p.add_argument("--receipt-dir", type=Path, required=True)
    p.add_argument("--godot", type=Path, default=DEFAULT_GODOT)
    p.add_argument("--jdk", type=Path, default=DEFAULT_JDK)
    p.add_argument("--android-sdk", type=Path, default=DEFAULT_SDK)
    p.add_argument("--bundletool", type=Path, default=DEFAULT_BUNDLETOOL)
    p.add_argument("--gradle-cache", type=Path, default=DEFAULT_GRADLE_CACHE)
    p.add_argument("--gradle-workers", type=int, default=6)
    p.add_argument("--gradle-parallel", action="store_true")
    p.add_argument("--seed-imports-from", action="append", type=Path, default=None)

    p = sub.add_parser("upload-ios")
    p.add_argument("--version", required=True)
    p.add_argument("--build", type=int, required=True)
    p.add_argument("--receipt-dir", type=Path, required=True)
    p.add_argument("--poll-timeout-s", type=int, default=600)

    p = sub.add_parser("submit-ios")
    p.add_argument("--version", required=True)
    p.add_argument("--build", type=int, required=True)
    p.add_argument("--receipt-dir", type=Path, required=True)
    p.add_argument("--whats-new", required=True)
    p.add_argument("--review-notes", required=True)

    p = sub.add_parser("upload-android")
    p.add_argument("--version", required=True)
    p.add_argument("--build", type=int, required=True)
    p.add_argument("--receipt-dir", type=Path, required=True)

    p = sub.add_parser("commit-android")
    p.add_argument("--version", required=True)
    p.add_argument("--build", type=int, required=True)
    p.add_argument("--receipt-dir", type=Path, required=True)
    p.add_argument("--whats-new", required=True)

    p = sub.add_parser("revert-play-data-safety")
    p.add_argument("--csv", type=Path, required=True)
    p.add_argument("--expected-sha256", required=True)
    p.add_argument("--receipt-dir", type=Path, required=True)

    args = parser.parse_args()
    handlers = {
        "preflight": cmd_preflight,
        "build-ios": cmd_build_ios,
        "build-android": cmd_build_android,
        "upload-ios": cmd_upload_ios,
        "submit-ios": cmd_submit_ios,
        "upload-android": cmd_upload_android,
        "commit-android": cmd_commit_android,
        "revert-play-data-safety": cmd_revert_play_data_safety,
    }
    return handlers[args.command](args)


if __name__ == "__main__":
    raise SystemExit(main())
