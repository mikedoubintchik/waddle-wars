#!/usr/bin/env python3
"""Build/test opt-in macOS ARM64 emulator interposer; no emulator operations."""
from pathlib import Path
import argparse
import datetime
import hashlib
import json
import os
import platform
import subprocess

SOURCE = Path(__file__).resolve().parent
REPO = SOURCE.parents[2]
DEFAULT_OUTPUT = REPO / "build/revenuecat-native/android-emulator-driver"
LIBRARY = "libww_emulator_metal_argument_buffers.dylib"
SOURCE_FILES = ("metal_argument_buffers.c", "setenv_fixture.c", "build.py")


def binding(path):
    return {"path": path.name, "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
            "bytes": path.stat().st_size}


def checked_output(path):
    path = Path(path).resolve()
    if not path.is_relative_to(REPO / "build"):
        raise ValueError("Generated output must stay inside this repository's ignored build directory")
    return path


def verified_build(output):
    try:
        receipt = json.loads((output / "fixture-receipt.json").read_text())
        return (receipt["checks_passed"] == 75 and receipt["checks_failed"] == 0
                and receipt["sources"] == [binding(SOURCE / n) for n in SOURCE_FILES]
                and receipt["library"] == binding(output / LIBRARY))
    except (OSError, ValueError, KeyError):
        return False


def build(output=DEFAULT_OUTPUT):
    output = checked_output(output)
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        raise ValueError("This local workaround is only validated for macOS ARM64")
    output.mkdir(parents=True, exist_ok=True)
    clang = subprocess.check_output(["xcrun", "--find", "clang"], text=True).strip()
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    flags = [clang, "-isysroot", sdk, "-arch", "arm64", "-O2", "-Wall", "-Wextra", "-Werror"]
    commands = [flags + ["-dynamiclib", str(SOURCE / "metal_argument_buffers.c"), "-o", str(output / LIBRARY)],
                flags + [str(SOURCE / "setenv_fixture.c"), "-o", str(output / "setenv_fixture")]]
    for command in commands:
        subprocess.run(command, check=True, capture_output=True, text=True, timeout=60)
    results = []
    cases = [("baseline-no-injection", "1", False, "0"), ("opt-in-unset", None, True, "0"),
             ("opt-in-disabled", "0", True, "0"), ("opt-in-nonexact", "01", True, "0"),
             ("opt-in-enabled", "1", True, "1")]
    for label, opt_in, inject, expected in cases:
        env = os.environ.copy()
        for key in ("WW_EMULATOR_METAL_ARGUMENT_BUFFERS", "DYLD_INSERT_LIBRARIES"):
            env.pop(key, None)
        if opt_in is not None:
            env["WW_EMULATOR_METAL_ARGUMENT_BUFFERS"] = opt_in
        if inject:
            env["DYLD_INSERT_LIBRARIES"] = str(output / LIBRARY)
        result = subprocess.run([str(output / "setenv_fixture"), expected], env=env,
                                capture_output=True, text=True, check=True, timeout=5)
        if result.stdout.strip() != "PASS 15 checks" or result.stderr:
            raise RuntimeError(f"Fixture failed: {label}")
        results.append({"case": label, "passed": 15, "failed": 0})
    receipt = {"schema": 1, "utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
               "status": "fixture_passed_native_acceptance_separate", "commands": commands,
               "sources": [binding(SOURCE / n) for n in SOURCE_FILES],
               "library": binding(output / LIBRARY), "results": results,
               "checks_passed": 75, "checks_failed": 0, "emulator_started": False,
               "sdk_binaries_modified": False, "native_visual_acceptance": False}
    (output / "fixture-receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    return output / LIBRARY


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args(argv)
    print(build(args.output))


if __name__ == "__main__":
    main()
