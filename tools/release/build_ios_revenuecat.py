#!/usr/bin/env python3
"""Build an isolated RevenueCat Godot iOS plugin; never install or enable it.

The Swift package includes pinned RevenueCat source. This compiles that package,
Godot's tiny Objective-C++ binding, and its resource bundle for one SDK/arch.
No signing, store/API credentials, app export, deployment, or purchase occurs.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "native/ios/WaddleRevenueCat"
GODOT_COMMIT = "a13da4feb8d8aefc283c3763d33a2f170a18d541"


def output(args):
    return subprocess.check_output(args, text=True).strip()


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot-source", type=Path, required=True)
    parser.add_argument("--variant", choices=("device", "simulator"), default="simulator")
    parser.add_argument("--architecture", choices=("arm64", "x86_64"), default="arm64")
    parser.add_argument("--mode", choices=("debug", "release"), default="debug")
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    headers, destination = args.godot_source.resolve(), args.destination.resolve()
    if destination.exists():
        parser.error("destination must be new")
    if args.variant == "device" and args.architecture != "arm64":
        parser.error("device requires arm64")
    if output(["git", "-C", str(headers), "rev-parse", "HEAD"]) != GODOT_COMMIT:
        parser.error("Godot headers must match pinned 4.7.1 source commit")
    for relative in ("core/version_generated.gen.h", "core/object/gdvirtual.gen.h", "core/disabled_classes.gen.h"):
        if not (headers / relative).is_file():
            parser.error("Godot generated headers missing")
    sdk_name = "iphoneos" if args.variant == "device" else "iphonesimulator"
    sdk = output(["xcrun", "--sdk", sdk_name, "--show-sdk-path"])
    triple = args.architecture + "-apple-ios15.0" + ("-simulator" if args.variant == "simulator" else "")
    sources = [p for p in SOURCE.rglob("*") if p.is_file() and not any(part.startswith(".") for part in p.relative_to(SOURCE).parts)]
    source_hashes = {str(p.relative_to(SOURCE)): digest(p) for p in sources}
    destination.mkdir(parents=True)
    scratch = destination / "swift-build"
    command = ["swift", "build", "--package-path", str(SOURCE), "--scratch-path", str(scratch),
               "--configuration", args.mode, "--triple", triple, "--sdk", sdk, "--jobs", "2"]
    subprocess.run(command, check=True)
    binary = Path(output(command + ["--show-bin-path"]))
    # Emit the ObjC-visible header only. The complete package archive already
    # includes this Swift class and every RevenueCat object exactly once.
    objc_header = destination / "WaddleRevenueCatBridge-Swift.h"
    swift_args = ["xcrun", "swiftc", "-swift-version", "5", "-parse-as-library", "-module-name", "WaddleRevenueCatBridge",
                  "-target", triple, "-sdk", sdk, "-I", str(binary / "Modules"),
                  "-emit-module", "-emit-module-path", str(destination / "WaddleRevenueCatBridge.swiftmodule"),
                  "-emit-objc-header", "-emit-objc-header-path", str(objc_header),
                  str(SOURCE / "Sources/WaddleRevenueCatBridge/WWRevenueCatBridge.swift")]
    if args.mode == "debug":
        swift_args += ["-D", "DEBUG"]
    subprocess.run(swift_args, check=True)
    defines = ["IOS_ENABLED", "APPLE_EMBEDDED_ENABLED", "UNIX_ENABLED", "COREAUDIO_ENABLED", "THREADS_ENABLED", "NDEBUG"]
    if args.variant == "simulator":
        defines.append("IOS_SIMULATOR")
    if args.mode == "debug":
        defines.append("DEBUG_ENABLED")
    objc_object = destination / "waddle-revenuecat.o"
    subprocess.run(["xcrun", "clang++", "-std=c++17", "-target", triple, "-isysroot", sdk,
                    "-fobjc-arc", "-fblocks", "-fmodules", "-fcxx-modules", "-fvisibility=hidden",
                    "-I", str(headers), "-I", str(headers / "platform/ios"), "-I", str(destination),
                    *["-D" + value for value in defines], "-c", str(SOURCE / "waddle_revenuecat.mm"),
                    "-o", str(objc_object)], check=True)
    archive = destination / f"WaddleRevenueCat.{args.mode}.a"
    subprocess.run(["xcrun", "libtool", "-static", "-o", str(archive),
                    str(binary / "libWaddleRevenueCatBridge.a"), str(objc_object)], check=True)
    symbols = output(["xcrun", "nm", "-g", str(archive)])
    for entry in ("init_waddle_revenuecat", "deinit_waddle_revenuecat"):
        if not any(line.strip().endswith(" T __Z" + str(len(entry)) + entry + "v") for line in symbols.splitlines()):
            raise RuntimeError("Godot C++ entrypoint missing: " + entry)
    shutil.copytree(binary / "RevenueCat_RevenueCat.bundle", destination / "RevenueCat_RevenueCat.bundle")
    shutil.copy2(SOURCE / "WaddleRevenueCat.gdip", destination / "WaddleRevenueCat.gdip")
    if source_hashes != {str(p.relative_to(SOURCE)): digest(p) for p in sources}:
        raise RuntimeError("sources changed during build")
    receipt = {"state": "compiled_unverified", "plugin": "WaddleRevenueCat", "sdk_version": "5.95.0",
               "godot_source_commit": GODOT_COMMIT, "variant": args.variant, "architecture": args.architecture,
               "mode": args.mode, "target_triple": triple, "source_sha256": source_hashes,
               "archive_sha256": digest(archive), "native_purchase_verified": False, "store_ready": False}
    (destination / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
