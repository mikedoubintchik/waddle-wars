#!/usr/bin/env python3
"""Native-only loopback Test Store API; no Web export, watcher or game process.

Keep config and identity files in ignored build/ storage. A new identity path
creates a separate A/B namespace; existing identity files are never reset.
Purchase, restore and entitlement behavior remain in the existing SDK/backend.
"""
from __future__ import annotations

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import sys

from revenuecat_backend import RevenueCatBackend, load_test_key

MAX_BODY_BYTES = 8192


def handler_for(backend):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_args):
            pass  # Request targets, headers and provider details are private.

        def _respond(self, status, payload):
            data = json.dumps(payload).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("Connection", "close")
            self.end_headers()
            self.close_connection = True
            if self.command != "HEAD":
                self.wfile.write(data)

        def send_error(self, code, message=None, explain=None):
            self._respond(code, {"error": "invalid_http_request"})

        def _dispatch(self):
            lengths = self.headers.get_all("Content-Length", [])
            # Do not accept ambiguous framing or unbounded chunked input.
            if self.headers.get("Transfer-Encoding") or len(lengths) > 1:
                self._respond(400, {"error": "invalid_request_length"})
                return
            value = lengths[0] if lengths else "0"
            if not value.isascii() or not value.isdecimal():
                self._respond(400, {"error": "invalid_request_length"})
                return
            if len(value) > 8 or int(value) > MAX_BODY_BYTES:
                self._respond(413, {"error": "request_body_too_large"})
                return
            length = int(value)
            raw = self.rfile.read(length)
            if len(raw) != length:
                self._respond(400, {"error": "incomplete_request_body"})
                return
            try:
                body = json.loads(raw) if length else None
            except (ValueError, UnicodeDecodeError):
                self._respond(400, {"error": "invalid_json"})
                return
            if length and not isinstance(body, dict):
                self._respond(400, {"error": "json_object_required"})
                return
            try:
                result = backend.handle(self.command, self.path, dict(self.headers), body)
            except Exception:
                self._respond(500, {"error": "local_request_failed"})
                return
            status, payload = result if result is not None else (404, {"error": "local_route_unavailable"})
            self._respond(status, payload)

        do_GET = _dispatch
        do_POST = _dispatch

    return Handler


class NativeServer(ThreadingHTTPServer):
    def handle_error(self, _request, _client_address):
        print("Native Test Store request failed.", file=sys.stderr)

    def get_request(self):
        request, address = super().get_request()
        request.settimeout(15)
        return request, address


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, required=True, help="Existing ignored Test Store key config")
    parser.add_argument("--identities", type=Path, required=True, help="Ignored persistent A/B identity file; new path creates a fresh namespace")
    parser.add_argument("--port", type=int, default=54621)
    parser.add_argument("--android-emulator", action="store_true",
                        help="Allow the exact native emulator Host 10.0.2.2 at this port; server remains loopback-only")
    args = parser.parse_args(argv)
    if not 1024 <= args.port <= 65535:
        parser.error("port must be between 1024 and 65535")
    server = None
    try:
        backend = RevenueCatBackend(api_key=load_test_key(args.config),
            identity_path=args.identities, allowed_origins=[f"http://127.0.0.1:{args.port}"],
            allow_android_emulator=args.android_emulator)
        server = NativeServer(("127.0.0.1", args.port), handler_for(backend))
        print(f"Native RevenueCat Test Store: http://127.0.0.1:{args.port}/ (no charges)", flush=True)
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    except (OSError, ValueError):
        print("Native Test Store server unavailable; check ignored config, identities and port.", file=sys.stderr)
        return 1
    finally:
        if server is not None:
            server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
