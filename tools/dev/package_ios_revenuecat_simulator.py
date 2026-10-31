#!/usr/bin/env python3
"""Package real ARM64 simulator Debug engine archives into an isolated template.

No installed template, source project, signing setup, or release artifact changes.
Only a simulator Debug engine is advertised; missing variants are never faked.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine-bin", type=Path, required=True)
    parser.add_argument("--base-template", type=Path, required=True)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    if args.destination.exists():
        parser.error("destination must be new")
    libraries = {
        "libgodot.ios.debug.xcframework": args.engine_bin / "libgodot.ios.template_debug.arm64.simulator.a",
        "libgodot_camera.ios.debug.xcframework": args.engine_bin / "libgodot_camera.ios.template_debug.arm64.simulator.a",
    }
    evidence = []
    for framework, archive in libraries.items():
        if not archive.is_file():
            parser.error(f"missing real simulator Debug archive: {archive}")
        arch = subprocess.check_output(["xcrun", "lipo", "-archs", str(archive)], text=True).strip()
        if arch != "arm64":
            parser.error(f"expected ARM64 only, got {arch}: {archive}")
        commands = subprocess.check_output(["xcrun", "otool", "-l", str(archive)], text=True)
        platforms = re.findall(r"\bplatform\s+(\S+)", commands)
        if not platforms or any(value not in {"7", "IOSSIMULATOR"} for value in platforms):
            parser.error(f"archive contains missing or non-simulator platform records: {archive}")
        evidence.append({"framework": framework, "archive": str(archive.resolve()),
                         "sha256": hashlib.sha256(archive.read_bytes()).hexdigest(),
                         "architecture": arch, "simulator_object_records": len(platforms)})
    args.destination.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(args.base_template) as source, ZipFile(args.destination, "w", ZIP_DEFLATED) as target:
        for item in source.infolist():
            # Keep Xcode scaffolding/resources and auxiliary SDK frameworks;
            # replace every Godot engine variant with the verified Debug pair.
            if item.filename.startswith("libgodot"):
                continue
            with source.open(item) as reader, target.open(item, "w") as writer:
                shutil.copyfileobj(reader, writer)
        for framework, archive in libraries.items():
            identifier = "ios-arm64-simulator"
            name = "libgodot_camera.a" if "camera" in framework else "libgodot.a"
            info = {"CFBundlePackageType": "XFWK", "XCFrameworkFormatVersion": "1.0",
                    "AvailableLibraries": [{"LibraryIdentifier": identifier, "LibraryPath": name,
                                            "SupportedArchitectures": ["arm64"],
                                            "SupportedPlatform": "ios",
                                            "SupportedPlatformVariant": "simulator"}]}
            target.writestr(framework + "/Info.plist", plistlib.dumps(info))
            target.write(archive, framework + "/" + identifier + "/" + name)
    receipt = {"debug_only": True, "simulator_only": True, "engine_archives": evidence,
               "base_template": str(args.base_template.resolve()),
               "base_template_sha256": hashlib.sha256(args.base_template.read_bytes()).hexdigest(),
               "template_sha256": hashlib.sha256(args.destination.read_bytes()).hexdigest(),
               "template": str(args.destination.resolve()), "app_link_verified": False}
    args.destination.with_suffix(".receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
