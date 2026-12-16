#!/usr/bin/env python3
"""Run local QA commands on one explicitly selected, installed iOS 27.x simulator."""

import argparse
import json
import re
import subprocess


RUNTIME_ID = re.compile(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-27(?:-\d+){1,2}")
RUNTIME_VERSION = re.compile(r"27\.\d+(?:\.\d+)?")
DEVICE_ID = re.compile(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}", re.I)


def validate_device(inventory, requested):
    runtimes = [
        runtime["identifier"] for runtime in inventory.get("runtimes", [])
        if runtime.get("isAvailable") is True
        and RUNTIME_ID.fullmatch(runtime.get("identifier", ""))
        and RUNTIME_VERSION.fullmatch(runtime.get("version", ""))
    ]
    if not runtimes:
        raise ValueError("No available iOS 27.x simulator runtime. Install one manually in Xcode Components.")
    for runtime in runtimes:
        for device in inventory.get("devices", {}).get(runtime, []):
            udid = device.get("udid", "")
            if (udid.lower() == requested.lower() and device.get("isAvailable") is True
                    and device.get("state") in {"Booted", "Shutdown"}):
                return udid
    raise ValueError("The requested device is not an available iOS 27.x simulator.")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True, metavar="UUID")
    actions = parser.add_subparsers(dest="action", required=True)
    for action in ("check", "boot", "bootstatus", "shutdown"):
        actions.add_parser(action)
    for action, argument in (("install", "app_path"), ("launch", "bundle_id"),
                             ("terminate", "bundle_id"), ("openurl", "url"),
                             ("screenshot", "output_path")):
        actions.add_parser(action).add_argument("operand", metavar=argument)
    args = parser.parse_args(argv)
    if not DEVICE_ID.fullmatch(args.device):
        parser.error("--device must be a simulator UUID; names and 'booted' are not allowed.")

    simctl = ["xcrun", "simctl"]
    try:
        inventory = json.loads(subprocess.check_output([*simctl, "list", "-j"], text=True))
        device = validate_device(inventory, args.device)
        if args.action == "check":
            print(device)
            return 0
        if args.action == "screenshot":
            operation = ["io", device, "screenshot", args.operand]
        else:
            operation = [args.action, device]
            if args.action == "bootstatus":
                operation.append("-b")
            elif hasattr(args, "operand"):
                operation.append(args.operand)
        return subprocess.run([*simctl, *operation], check=False).returncode
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"iOS simulator: {error}\n")


if __name__ == "__main__":
    raise SystemExit(main())
