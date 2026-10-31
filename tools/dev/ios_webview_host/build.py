#!/usr/bin/env python3
"""Build only the standalone Simulator Debug WebKit shell; never install/launch."""
from pathlib import Path
from datetime import datetime, timezone
import argparse
import hashlib
import json
import plistlib
import subprocess

HERE = Path(__file__).resolve().parent
APP_NAME = "WaddleRevenueCatWebView"
BUNDLE_ID = "com.blubberandbyte.waddlewars.revenuecatwebdev"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New output directory; existing directories refused")
    args = parser.parse_args()
    output = args.output.resolve()
    if output.exists():
        parser.error("Output already exists; preserve it and choose a new directory")
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True).strip()
    sdk_version = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"], text=True).strip()
    app = output / (APP_NAME + ".app")
    app.mkdir(parents=True)
    info = {
        "CFBundleIdentifier": BUNDLE_ID, "CFBundleExecutable": APP_NAME,
        "CFBundleName": APP_NAME, "CFBundleDisplayName": "Waddle Web Test",
        "CFBundlePackageType": "APPL", "CFBundleVersion": "1",
        "CFBundleShortVersionString": "0.1", "CFBundleDevelopmentRegion": "en",
        "MinimumOSVersion": "17.0", "LSRequiresIPhoneOS": True,
        "CFBundleSupportedPlatforms": ["iPhoneSimulator"], "UIDeviceFamily": [1, 2],
        "UILaunchScreen": {},
        "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait", "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"],
        "NSAppTransportSecurity": {
            "NSAllowsLocalNetworking": True,
            "NSExceptionDomains": {"127.0.0.1": {"NSExceptionAllowsInsecureHTTPLoads": True}}
        }
    }
    (app / "Info.plist").write_bytes(plistlib.dumps(info))
    command = ["xcrun", "--sdk", "iphonesimulator", "swiftc", "-parse-as-library",
               "-D", "DEBUG", "-Onone", "-sdk", sdk,
               "-target", "arm64-apple-ios17.0-simulator", "-framework", "UIKit",
               "-framework", "WebKit", "-module-cache-path", str(output / "ModuleCache"),
               str(HERE / "Host.swift"), "-o", str(app / APP_NAME)]
    with (output / "build.log").open("w") as log:
        subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, check=True)
        subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", "--timestamp=none", str(app)], stdout=log, stderr=subprocess.STDOUT, check=True)
        subprocess.run(["/usr/bin/codesign", "--verify", "--strict", str(app)], stdout=log, stderr=subprocess.STDOUT, check=True)
    platform = subprocess.check_output(["xcrun", "vtool", "-show-build", str(app / APP_NAME)], text=True)
    if "IOSSIMULATOR" not in platform:
        raise RuntimeError("Produced executable is not an iOS Simulator binary")
    (output / "platform.txt").write_text(platform)
    receipt = {
        "built_utc": datetime.now(timezone.utc).isoformat(), "sdk_version": sdk_version,
        "bundle_id": BUNDLE_ID, "entry_url": "http://127.0.0.1:54620/", "command": command,
        "scope": "Simulator Debug WKWebView host. Existing Godot Web export and RevenueCat JS; no native Godot/Swift SDK acceptance.",
        "files": [{"path": str(p.relative_to(output)), "sha256": hashlib.sha256(p.read_bytes()).hexdigest(), "bytes": p.stat().st_size}
                  for p in sorted(app.rglob("*")) if p.is_file()],
        "source_sha256": hashlib.sha256((HERE / "Host.swift").read_bytes()).hexdigest(),
        "installed": False, "launched": False, "gameplay_verified": False, "purchase_verified": False
    }
    (output / "build-receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(app)


if __name__ == "__main__":
    main()
