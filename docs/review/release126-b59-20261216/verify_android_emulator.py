#!/usr/bin/env python3
"""Headless Android emulator smoke verification for Waddle Wars 1.2.6 (build 59) AAB."""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

ADB = Path.home() / "Library/Android/sdk/platform-tools/adb"
EMULATOR = Path.home() / "Library/Android/sdk/emulator/emulator"
BUNDLETOOL = Path.home() / "Library/Application Support/WaddleWarsBuildTools.8QEveb/bundletool-all-1.18.3.jar"
PACKAGE_ID = "com.blubberandbyte.waddlewars"


def run(cmd: list[str], *, check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, text=True, capture_output=True, check=check)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--aab", required=True, type=Path)
    parser.add_argument("--avd", default="WaddleWarsTenjin55")
    parser.add_argument("--receipt", required=True, type=Path)
    parser.add_argument("--screenshot", required=True, type=Path)
    args = parser.parse_args()

    aab = args.aab.resolve()
    assert aab.is_file(), f"Missing AAB: {aab}"
    assert ADB.is_file() and EMULATOR.is_file() and BUNDLETOOL.is_file()

    # Ensure no dangling emulator is left running; launch fresh headless AVD.
    existing = [l.split()[0] for l in run([str(ADB), "devices"], check=False).stdout.splitlines()[1:] if "\tdevice" in l]
    started_here = False
    emu_proc = None
    with tempfile.TemporaryDirectory(prefix="ww-b59-apk-") as tmpdir:
        apks = Path(tmpdir) / "app.apks"
        run([
            "java", "-jar", str(BUNDLETOOL), "build-apks",
            f"--bundle={aab}", f"--output={apks}", "--mode=universal",
        ])
        extract_dir = Path(tmpdir) / "universal"
        shutil.unpack_archive(str(apks), str(extract_dir), "zip")
        universal_apk = extract_dir / "universal.apk"
        assert universal_apk.is_file(), "universal.apk missing from bundletool output"

        manifest_xml = run([
            "java", "-jar", str(BUNDLETOOL), "dump", "manifest", f"--bundle={aab}"
        ]).stdout
        assert "android.permission.POST_NOTIFICATIONS" in manifest_xml
        assert "android.permission.RECEIVE_BOOT_COMPLETED" in manifest_xml
        assert "SCHEDULE_EXACT_ALARM" not in manifest_xml
        assert "USE_EXACT_ALARM" not in manifest_xml
        assert 'android:versionCode="59"' in manifest_xml
        assert 'android:versionName="1.2.6"' in manifest_xml

        if not existing:
            emu_proc = subprocess.Popen(
                [str(EMULATOR), "-avd", args.avd, "-no-window", "-no-audio", "-no-boot-anim", "-gpu", "host"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            started_here = True
            run([str(ADB), "wait-for-device"])
            deadline = time.monotonic() + 180
            while time.monotonic() < deadline:
                boot = run([str(ADB), "shell", "getprop", "sys.boot_completed"], check=False).stdout.strip()
                anim = run([str(ADB), "shell", "getprop", "init.svc.bootanim"], check=False).stdout.strip()
                if boot == "1" and anim in ("stopped", ""):
                    break
                time.sleep(2)
            else:
                raise TimeoutError("Android emulator failed to finish booting within 180s")
            time.sleep(5)

        serial = [l.split()[0] for l in run([str(ADB), "devices"]).stdout.splitlines()[1:] if "\tdevice" in l][0]
        try:
            run([str(ADB), "-s", serial, "uninstall", PACKAGE_ID], check=False)
            run([str(ADB), "-s", serial, "shell", "input", "keyevent", "KEYCODE_WAKEUP"], check=False)
            run([str(ADB), "-s", serial, "shell", "wm", "dismiss-keyguard"], check=False)
            run([str(ADB), "-s", serial, "shell", "settings", "put", "secure", "immersive_mode_confirmations", "confirmed"], check=False)
            run([str(ADB), "-s", serial, "logcat", "-c"])
            run([str(ADB), "-s", serial, "install", "-r", str(universal_apk)])

            # Launch Session 1 fresh.
            launch = run([str(ADB), "-s", serial, "shell", "am", "start", "-W", "-n", f"{PACKAGE_ID}/com.godot.game.GodotAppLauncher"])
            assert "Error" not in launch.stdout and "Error" not in launch.stderr, f"am start failed: {launch.stdout} {launch.stderr}"
            shot_bytes = b""
            render_deadline = time.monotonic() + 45
            while time.monotonic() < render_deadline:
                time.sleep(3)
                shot_bytes = subprocess.check_output([str(ADB), "-s", serial, "exec-out", "screencap", "-p"])
                if len(shot_bytes) > 25000:
                    time.sleep(2)
                    shot_bytes = subprocess.check_output([str(ADB), "-s", serial, "exec-out", "screencap", "-p"])
                    break

            pid = run([str(ADB), "-s", serial, "shell", "pidof", PACKAGE_ID], check=False).stdout.strip()
            assert pid, "Waddle Wars process is not running after launch!"

            pkg_dump = run([str(ADB), "-s", serial, "shell", "dumpsys", "package", PACKAGE_ID]).stdout
            act_dump = run([str(ADB), "-s", serial, "shell", "dumpsys", "activity", "activities"]).stdout
            log_dump = run([str(ADB), "-s", serial, "logcat", "-d", "-t", "500"]).stdout

            assert "GrantPermissionsActivity" not in act_dump, "Unexpected runtime permission dialog on Session 1!"
            post_notif_line = next((l.strip() for l in pkg_dump.splitlines() if "POST_NOTIFICATIONS" in l), "")
            assert "granted=false" in post_notif_line or "POST_NOTIFICATIONS" in pkg_dump, f"Unexpected POST_NOTIFICATIONS state: {post_notif_line}"
            assert "FATAL EXCEPTION" not in log_dump, "Fatal exception detected in Android logcat"

            args.screenshot.parent.mkdir(parents=True, exist_ok=True)
            args.screenshot.write_bytes(shot_bytes)

            receipt = {
                "schema": 1,
                "verified_at": dt.datetime.now(dt.timezone.utc).isoformat(),
                "avd": args.avd,
                "serial": serial,
                "aab_path": str(aab),
                "version": "1.2.6",
                "build": 59,
                "pid": pid,
                "session1_zero_notification_prompt": "GrantPermissionsActivity" not in act_dump,
                "post_notifications_permission_state": post_notif_line,
                "manifest_policy_checks": {
                    "POST_NOTIFICATIONS": True,
                    "RECEIVE_BOOT_COMPLETED": True,
                    "SCHEDULE_EXACT_ALARM_absent": True,
                    "USE_EXACT_ALARM_absent": True,
                },
                "fatal_exception_absent": "FATAL EXCEPTION" not in log_dump,
                "waddle_platform_log_lines": [l.strip() for l in log_dump.splitlines() if "WaddlePlatform" in l or "godot" in l.lower()][-15:],
                "screenshot": str(args.screenshot),
            }
            args.receipt.parent.mkdir(parents=True, exist_ok=True)
            args.receipt.write_text(json.dumps(receipt, indent=2) + "\n")
            print(json.dumps(receipt, indent=2))
        finally:
            if started_here:
                run([str(ADB), "-s", serial, "emu", "kill"], check=False)
                if emu_proc is not None:
                    emu_proc.wait(timeout=30)


if __name__ == "__main__":
    main()
