#!/usr/bin/env python3
"""Wrapped SDK batch builder: rebuild and install WaddlePlatform (Android) and WaddleStoreKit (iOS)."""
from __future__ import annotations

import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

REPO = Path("/Users/ninja/Fun/waddle-wars")
GODOT_SOURCE = REPO / "build/preserved-native-source/shop-local-purchases/godot-ios-metal-simulator-source"
WRAPPER_ROOT = GODOT_SOURCE / "platform/android/java"
ANDROID_PLUGIN_SRC = REPO / "native/android/WaddlePlatform"
ANDROID_ADDON_BIN = REPO / "addons/WaddlePlatform/bin"
IOS_INSTALL_DIR = REPO / "ios/plugins/WaddleStoreKit"
RECEIPT_OUT = REPO / "docs/review/release126-b59-20261216/sdk-plugins-receipt.json"

REQUIRED_ANDROID_CLASSES = {
    "com/blubberandbyte/waddlewars/platform/WaddlePlatform.class",
    "com/blubberandbyte/waddlewars/platform/StreakReminderScheduler.class",
    "com/blubberandbyte/waddlewars/platform/StreakReminderReceiver.class",
}
REQUIRED_IOS_SYMBOLS = (
    "init_waddle_storekit",
    "deinit_waddle_storekit",
    "share_text",
    "notifications_available",
    "notification_permission_status",
    "request_notification_permission",
    "schedule_streak_reminder",
    "cancel_streak_reminder",
)


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_aar(aar_path: Path, variant: str) -> dict:
    assert aar_path.is_file(), f"Missing AAR: {aar_path}"
    with zipfile.ZipFile(aar_path, "r") as zf:
        names = set(zf.namelist())
        assert "AndroidManifest.xml" in names, f"{aar_path} missing AndroidManifest.xml"
        assert "classes.jar" in names, f"{aar_path} missing classes.jar"
        manifest = zf.read("AndroidManifest.xml").decode("utf-8", errors="replace")
        assert "android.permission.POST_NOTIFICATIONS" in manifest, f"{variant} AAR missing POST_NOTIFICATIONS"
        assert "android.permission.RECEIVE_BOOT_COMPLETED" in manifest, f"{variant} AAR missing RECEIVE_BOOT_COMPLETED"
        assert "SCHEDULE_EXACT_ALARM" not in manifest, f"{variant} AAR unexpectedly declares SCHEDULE_EXACT_ALARM"
        assert "USE_EXACT_ALARM" not in manifest, f"{variant} AAR unexpectedly declares USE_EXACT_ALARM"
        classes_bytes = zf.read("classes.jar")
    jar_tmp = aar_path.with_suffix(".classes.jar")
    jar_tmp.write_bytes(classes_bytes)
    try:
        with zipfile.ZipFile(jar_tmp, "r") as jf:
            class_names = set(jf.namelist())
            missing = REQUIRED_ANDROID_CLASSES - class_names
            assert not missing, f"{variant} AAR missing classes: {sorted(missing)}"
    finally:
        jar_tmp.unlink(missing_ok=True)
    return {"path": str(aar_path), "sha256": sha256_file(aar_path), "bytes": aar_path.stat().st_size}


def build_android_plugin(sdk_root: Path) -> dict:
    android_root = sdk_root / "android-platform"
    source_dir = android_root / "source"
    gradle_home = android_root / "gradle-user"
    if source_dir.exists():
        shutil.rmtree(source_dir)
    shutil.copytree(ANDROID_PLUGIN_SRC, source_dir)
    shutil.copy2(WRAPPER_ROOT / "gradlew", source_dir / "gradlew")
    (source_dir / "gradlew").chmod(0o755)
    (source_dir / "gradle/wrapper").mkdir(parents=True, exist_ok=True)
    for rel in ("gradle-wrapper.jar", "gradle-wrapper.properties"):
        shutil.copy2(WRAPPER_ROOT / "gradle/wrapper" / rel, source_dir / "gradle/wrapper" / rel)
    sdk_dir = Path(os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or Path.home() / "Library/Android/sdk")
    assert sdk_dir.is_dir(), f"Missing Android SDK dir: {sdk_dir}"
    (source_dir / "local.properties").write_text(f"sdk.dir={sdk_dir}\n")
    gradle_home.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env["GRADLE_USER_HOME"] = str(gradle_home)
    env["ANDROID_HOME"] = str(sdk_dir)
    env["ANDROID_SDK_ROOT"] = str(sdk_dir)
    subprocess.run(
        ["./gradlew", "assembleDebug", "assembleRelease", "--no-daemon"],
        cwd=source_dir,
        env=env,
        check=True,
    )
    debug_src = source_dir / "build/outputs/aar/WaddlePlatform-debug.aar"
    release_src = source_dir / "build/outputs/aar/WaddlePlatform-release.aar"
    verify_aar(debug_src, "debug")
    verify_aar(release_src, "release")

    (ANDROID_ADDON_BIN / "debug").mkdir(parents=True, exist_ok=True)
    (ANDROID_ADDON_BIN / "release").mkdir(parents=True, exist_ok=True)
    debug_dst = ANDROID_ADDON_BIN / "debug/WaddlePlatform-debug.aar"
    release_dst = ANDROID_ADDON_BIN / "release/WaddlePlatform-release.aar"
    shutil.copy2(debug_src, debug_dst)
    shutil.copy2(release_src, release_dst)
    debug_meta = verify_aar(debug_dst, "installed-debug")
    release_meta = verify_aar(release_dst, "installed-release")
    receipt = {
        "schema": 1,
        "built_at": dt.datetime.now(dt.timezone.utc).isoformat(),
        "source_hashes": {
            p.relative_to(REPO).as_posix(): sha256_file(p)
            for p in sorted(ANDROID_PLUGIN_SRC.rglob("*"))
            if p.is_file()
        },
        "artifacts": {"debug": debug_meta, "release": release_meta},
        "manifest_assertions": {
            "required_permissions": ["POST_NOTIFICATIONS", "RECEIVE_BOOT_COMPLETED"],
            "forbidden_permissions": ["SCHEDULE_EXACT_ALARM", "USE_EXACT_ALARM"],
            "verified": True,
        },
        "verified_classes": sorted(REQUIRED_ANDROID_CLASSES),
    }
    (android_root / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    return receipt


def verify_ios_archive_symbols(archive_path: Path) -> None:
    nm_out = subprocess.check_output(["xcrun", "nm", "-g", "-U", str(archive_path)], text=True)
    for sym in REQUIRED_IOS_SYMBOLS:
        assert sym in nm_out, f"Missing required iOS symbol {sym!r} in {archive_path}"


def build_ios_plugin(sdk_root: Path) -> dict:
    ios_out = sdk_root / "ios-storekit"
    if ios_out.exists():
        shutil.rmtree(ios_out)
    subprocess.run(
        [
            sys.executable,
            str(REPO / "tools/release/build_ios_billing.py"),
            "--godot-source",
            str(GODOT_SOURCE),
            str(ios_out),
        ],
        cwd=REPO,
        check=True,
    )
    verify_ios_archive_symbols(ios_out / "WaddleStoreKit.debug.a")
    verify_ios_archive_symbols(ios_out / "WaddleStoreKit.release.a")
    backup = sdk_root / "ios-storekit-prior-backup"
    if backup.exists():
        shutil.rmtree(backup)
    if IOS_INSTALL_DIR.exists():
        shutil.move(str(IOS_INSTALL_DIR), str(backup))
    try:
        subprocess.run(
            [sys.executable, str(REPO / "tools/release/install_ios_billing.py"), str(ios_out)],
            cwd=REPO,
            check=True,
        )
    except Exception:
        if backup.exists() and not IOS_INSTALL_DIR.exists():
            shutil.move(str(backup), str(IOS_INSTALL_DIR))
        raise
    if backup.exists():
        shutil.rmtree(backup)
    build_receipt = json.loads((IOS_INSTALL_DIR / "waddle_build_receipt.json").read_text())
    gdip_text = (IOS_INSTALL_DIR / "WaddleStoreKit.gdip").read_text()
    assert "UserNotifications.framework" in gdip_text, "Installed WaddleStoreKit.gdip missing UserNotifications.framework"
    return {
        "install_dir": str(IOS_INSTALL_DIR),
        "verified_symbols": list(REQUIRED_IOS_SYMBOLS),
        "waddle_build_receipt": build_receipt,
    }


def main() -> None:
    batch_current = os.environ.get("WADDLE_BATCH_CURRENT", "").strip()
    if not batch_current:
        raise SystemExit("Must be executed via tools/storage/build_batch.py run (WADDLE_BATCH_CURRENT missing)")
    sdk_root = Path(batch_current).resolve()
    sdk_root.mkdir(parents=True, exist_ok=True)
    android_receipt = build_android_plugin(sdk_root)
    ios_receipt = build_ios_plugin(sdk_root)
    RECEIPT_OUT.parent.mkdir(parents=True, exist_ok=True)
    RECEIPT_OUT.write_text(json.dumps({
        "schema": 1,
        "built_at": dt.datetime.now(dt.timezone.utc).isoformat(),
        "batch_current": str(sdk_root),
        "android_waddle_platform": android_receipt,
        "ios_waddle_storekit": ios_receipt,
    }, indent=2) + "\n")
    print(f"[sdk] Built and installed WaddlePlatform + WaddleStoreKit -> {RECEIPT_OUT}")


if __name__ == "__main__":
    main()
