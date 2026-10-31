#!/usr/bin/env python3
"""Start one existing Android AVD with explicitly enabled local Metal workaround."""
from pathlib import Path
import argparse
import fcntl
import os
import platform
import re
import signal
import subprocess
import sys

from build import DEFAULT_OUTPUT, LIBRARY, build, checked_output, verified_build

FLAGS = ["-gpu", "host", "-no-snapshot-load", "-no-snapshot-save", "-no-boot-anim",
         "-no-audio", "-memory", "2048", "-cores", "4"]
EMBEDDED_FLAGS = ["-qt-hide-window", "-grpc-use-token", "-idle-grpc-timeout", "300"]


def existing_avd(name, android_home):
    if not re.fullmatch(r"[A-Za-z0-9_.-]+", name) or name in (".", ".."):
        raise ValueError("AVD name must be an existing simple name")
    avd_home = Path(os.environ.get("ANDROID_AVD_HOME", android_home / "avd"))
    ini = avd_home / (name + ".ini")
    if not ini.is_file():
        raise ValueError(f"Existing AVD not found: {name}")
    fields = dict(line.strip().split("=", 1) for line in ini.read_text().splitlines()
                  if "=" in line and not line.lstrip().startswith("#"))
    path = Path(fields["path"]) if fields.get("path") else android_home / fields.get("path.rel", "")
    if not (path / "config.ini").is_file():
        raise ValueError(f"Existing AVD configuration missing: {name}")
    return path


def emulator_pids(process_list):
    found = []
    for line in process_list.splitlines():
        fields = line.strip().split(None, 1)
        if len(fields) != 2 or not fields[0].isdigit():
            continue
        name = Path(fields[1]).name
        if name == "emulator" or name.startswith("qemu-system-"):
            found.append(int(fields[0]))
    return found


def require_no_emulator():
    listing = subprocess.check_output(["ps", "-axo", "pid=,comm="], text=True)
    pids = emulator_pids(listing)
    if pids:
        raise ValueError("Emulator already running; stop it normally before relaunching (PID "
                         + ", ".join(map(str, pids)) + ")")


def launch_environment(library, inherited):
    env = inherited.copy()
    if env.get("DYLD_INSERT_LIBRARIES"):
        raise ValueError("Refusing to combine with inherited DYLD_INSERT_LIBRARIES")
    env.update(WW_EMULATOR_METAL_ARGUMENT_BUFFERS="1", ANDROID_EMUGL_VERBOSE="1",
               DYLD_INSERT_LIBRARIES=str(library))
    return env


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--enable-metal-argument-buffers", action="store_true", required=True,
                        help="Explicitly opt into this local, unsupported driver workaround")
    parser.add_argument("--avd", required=True, help="Existing AVD; never created or wiped")
    parser.add_argument("--embedded", action="store_true",
                        help="Show emulator in Android Studio's Running Devices tool window")
    parser.add_argument("--sdk", type=Path, default=Path(os.environ.get("ANDROID_HOME", Path.home() / "Library/Android/sdk")))
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args(argv)
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        parser.error("Only macOS ARM64 is supported by this local diagnostic")
    android_home = Path(os.environ.get("ANDROID_USER_HOME", Path.home() / ".android"))
    try:
        existing_avd(args.avd, android_home)
        emulator = args.sdk.resolve() / "emulator/emulator"
        if not emulator.is_file() or not os.access(emulator, os.X_OK):
            raise ValueError("Android Emulator executable missing from supplied SDK")
        output = checked_output(args.output)
        # One lock across worktrees. This cannot prevent unrelated manual launches,
        # so also check live emulator processes before build and immediately before launch.
        with (android_home / "waddle-emulator-driver.lock").open("a") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise ValueError("Another Waddle emulator launcher already holds the lock") from None
            require_no_emulator()
            env = launch_environment(output / LIBRARY, os.environ)
            if not verified_build(output):
                build(output)
            require_no_emulator()
            command = [str(emulator), "-avd", args.avd, *FLAGS]
            if args.embedded:
                command.extend(EMBEDDED_FLAGS)
            print("Starting existing AVD with local Metal argument-buffer workaround; app data retained.", flush=True)
            child = subprocess.Popen(command, env=env, start_new_session=True)
            def forward(signum, _frame):
                if child.poll() is None:
                    try:
                        os.killpg(child.pid, signum)
                    except ProcessLookupError:
                        pass
            previous = {sig: signal.signal(sig, forward) for sig in (signal.SIGINT, signal.SIGTERM)}
            try:
                code = child.wait()
            finally:
                for sig, handler in previous.items():
                    signal.signal(sig, handler)
            return code if code >= 0 else 128 - code
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        parser.exit(1, f"Emulator launcher refused: {error}\n")


if __name__ == "__main__":
    sys.exit(main())
