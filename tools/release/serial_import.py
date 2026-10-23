#!/usr/bin/env python3
"""Serialize Godot imports in an isolated copy, restoring exact project bytes.

Godot 4.7.1 can crash in worker threads during fresh font import on this host.
This changes import scheduling only. It never substitutes cached imports, edits
font sidecars, filters tests, or leaves an override in an exported project.
"""
from __future__ import annotations

import argparse
from contextlib import contextmanager
import hashlib
import json
from pathlib import Path
import re
import signal
import subprocess
import sys
import threading


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _setting(data: bytes, section: bytes, key: bytes, value: bytes) -> bytes:
    """Change one setting without normalizing unrelated bytes or line endings."""
    newline = b"\r\n" if b"\r\n" in data else b"\n"
    pattern = rb"(?m)^\[" + re.escape(section) + rb"\][ \t]*\r?$"
    sections = list(re.finditer(pattern, data))
    if len(sections) > 1:
        raise ValueError("Ambiguous project settings section")
    line = key + b"=" + value + newline
    if not sections:
        return data + (b"" if data.endswith(b"\n") else newline) + b"[" + section + b"]" + newline + line
    start = sections[0].end()
    if data[start:start + 1] == b"\n":
        start += 1
    else:
        data = data[:start] + newline + data[start:]
        start += len(newline)
    next_section = re.search(rb"(?m)^\[", data[start:])
    end = start + next_section.start() if next_section else len(data)
    body = data[start:end]
    keys = list(re.finditer(rb"(?m)^" + re.escape(key) + rb"=[^\r\n]*(?:\r?\n|$)", body))
    if len(keys) > 1:
        raise ValueError("Ambiguous project import setting")
    if keys:
        row = keys[0]
        body = body[:row.start()] + line + body[row.end():]
    else:
        body += (b"" if not body or body.endswith(b"\n") else newline) + line
    return data[:start] + body + data[end:]


@contextmanager
def isolated_serial_import(project: Path, source_project: Path, receipt: Path,
                           *, user_dir_name: str | None = None):
    """Temporary editor setting; restore on success, errors, SIGINT and SIGTERM.

    Callers must wait for the child process before leaving this context.
    subprocess.run does that even when interrupted by the scoped signal handler.
    SIGKILL/power loss cannot run finally; a running receipt never counts as pass.
    """
    if threading.current_thread() is not threading.main_thread():
        raise ValueError("Serial import must run on the main thread")
    if not project.is_absolute() or not source_project.is_absolute() or not receipt.is_absolute():
        raise ValueError("Absolute isolated project, source and receipt paths required")
    project = project.resolve()
    source_project = source_project.resolve()
    settings = project / "project.godot"
    source_settings = source_project / "project.godot"
    if (project == source_project or (project / ".git").exists()
            or settings.is_symlink() or not settings.is_file()
            or not source_settings.is_file() or settings.samefile(source_settings)):
        raise ValueError("Serial import requires an isolated regular project copy")
    if (project / "override.cfg").exists() or (project / "override.cfg").is_symlink():
        raise ValueError("Existing override.cfg requires explicit review before import")
    if receipt.resolve().is_relative_to(project):
        raise ValueError("Import receipt must remain outside the exported project")
    original = settings.read_bytes()
    temporary = _setting(original, b"editor", b"import/use_multiple_threads", b"false")
    if user_dir_name is not None:
        if not user_dir_name or any(c in user_dir_name for c in '\r\n"\\'):
            raise ValueError("Invalid isolated import user directory")
        temporary = _setting(temporary, b"application", b"config/use_custom_user_dir", b"true")
        temporary = _setting(temporary, b"application", b"config/custom_user_dir_name",
                             json.dumps(user_dir_name).encode("utf-8"))
    record = {
        "schema_version": 1, "policy": "isolated-serial-import-v1",
        "project": str(project), "source_project": str(source_project),
        "tool_sha256": digest(Path(__file__).read_bytes()),
        "original_project_sha256": digest(original),
        "temporary_project_sha256": digest(temporary),
        "setting": "editor/import/use_multiple_threads=false",
        "isolated_user_directory": user_dir_name,
        "state": "running", "restored": False,
        "limitation": "SIGKILL or power loss cannot restore; incomplete receipt is never acceptance.",
    }
    # Refuse overwriting a prior attempt before touching the copied config.
    with receipt.open("x") as stream:
        json.dump(record, stream, indent=2)
        stream.write("\n")
    handlers = {}

    def interrupted(signum, _frame):
        record["signal"] = signum
        raise SystemExit(128 + signum)

    try:
        for signum in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            handlers[signum] = signal.signal(signum, interrupted)
        settings.write_bytes(temporary)
        yield record
        record["state"] = "completed" if record.get("exit_code", 0) == 0 else "failed"
    except BaseException as error:
        record["state"] = "interrupted" if isinstance(error, (KeyboardInterrupt, SystemExit)) else "failed"
        record["exception_type"] = type(error).__name__
        raise
    finally:
        try:
            settings.write_bytes(original)
            restored = settings.read_bytes()
            record["restored_project_sha256"] = digest(restored)
            record["restored"] = restored == original
            if not record["restored"]:
                raise ValueError("Isolated project configuration restoration failed")
        finally:
            for signum, handler in handlers.items():
                signal.signal(signum, handler)
            receipt.write_text(json.dumps(record, indent=2) + "\n")


def run_import(command: list[str], project: Path, source_project: Path,
               receipt: Path, *, timeout: float = 600) -> int:
    """CLI adapter for test harnesses; output remains on their original streams."""
    if "--import" not in command or "--path" not in command:
        raise ValueError("Serial adapter accepts an explicit Godot --path and --import only")
    if any(arg in command for arg in ("--export-release", "--export-debug", "--export-pack", "--script")):
        raise ValueError("Serial adapter cannot run a game, script or export")
    if command.count("--path") != 1 or command.count("--import") != 1:
        raise ValueError("Ambiguous import command")
    index = command.index("--path") + 1
    if index >= len(command) or Path(command[index]).resolve() != project.resolve():
        raise ValueError("Import command project differs from isolated project")
    with isolated_serial_import(project, source_project, receipt) as record:
        result = subprocess.run(command, check=False, timeout=timeout)
        record["exit_code"] = result.returncode
    return result.returncode if result.returncode >= 0 else 128 - result.returncode


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", required=True, type=Path)
    parser.add_argument("--source-project", required=True, type=Path)
    parser.add_argument("--receipt", required=True, type=Path)
    parser.add_argument("--timeout", type=float, default=600)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    try:
        return run_import(command, args.project, args.source_project, args.receipt, timeout=args.timeout)
    except (ValueError, OSError, subprocess.TimeoutExpired) as error:
        print(f"serial_import: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
