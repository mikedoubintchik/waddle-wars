#!/usr/bin/env python3
"""Issue one short-lived staging-v2 leaderboard test code from an owner-only secret.

Never print the secret or code. The output file is created exclusively with mode
0600; delete it after securely delivering the code to its intended tester.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import hmac
import json
import os
from pathlib import Path
import secrets
import stat
import time

AUDIENCE = "waddle-wars-staging-v2"
MAX_DAYS = 30


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).decode().rstrip("=")


def mint(secret_hex: str, *, now: int, days: int = 14, nonce: str | None = None) -> tuple[str, int]:
    if len(secret_hex) != 64 or any(c not in "0123456789abcdef" for c in secret_hex):
        raise ValueError("Expected 32-byte lowercase hex secret")
    if type(days) is not int or not 1 <= days <= MAX_DAYS:
        raise ValueError("Validity must be 1–30 days")
    if type(now) is not int or now <= 0:
        raise ValueError("Current epoch seconds required")
    nonce = nonce or secrets.token_hex(16)
    if len(nonce) != 32 or any(c not in "0123456789abcdef" for c in nonce):
        raise ValueError("Nonce must be 16-byte lowercase hex")
    expiry = now + days * 86400
    payload = json.dumps({"aud": AUDIENCE, "exp": expiry, "iat": now, "nonce": nonce},
                         separators=(",", ":"), sort_keys=True).encode()
    unsigned = f"wwt1.{b64url(payload)}"
    signature = hmac.new(bytes.fromhex(secret_hex), unsigned.encode(), hashlib.sha256).digest()
    return f"{unsigned}.{b64url(signature)}", expiry


def read_owner_secret(path: Path) -> str:
    metadata = path.lstat()
    if not stat.S_ISREG(metadata.st_mode) or metadata.st_uid != os.getuid() or metadata.st_mode & 0o077:
        raise ValueError("Secret file must be owner-only regular file")
    fd = os.open(path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0))
    try:
        opened = os.fstat(fd)
        if (not stat.S_ISREG(opened.st_mode) or opened.st_uid != os.getuid() or
                opened.st_mode & 0o077 or opened.st_ino != metadata.st_ino or
                opened.st_dev != metadata.st_dev):
            raise ValueError("Secret file changed or is not owner-only")
        secret = os.read(fd, 128).decode().strip()
    finally:
        os.close(fd)
    return secret


def write_code(path: Path, code: str) -> None:
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
    fd = os.open(path, flags, 0o600)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w") as output:
            output.write(code + "\n")
            output.flush()
            os.fsync(output.fileno())
    except BaseException:
        path.unlink(missing_ok=True)
        raise


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--secret-file", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--days", type=int, default=14)
    args = parser.parse_args()
    code, expiry = mint(read_owner_secret(args.secret_file), now=int(time.time()), days=args.days)
    write_code(args.output, code)
    print(json.dumps({"saved": str(args.output.resolve()), "expires_at": expiry}))


if __name__ == "__main__":
    main()
