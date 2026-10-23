import contextlib
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch

import native_revenuecat_server as server
from revenuecat_backend import RevenueCatBackend


class MemorySocket:
    """Exercise real HTTP parsing/serialization without opening a socket."""
    def __init__(self, request):
        self.request = io.BytesIO(request)
        self.response = bytearray()

    def makefile(self, *_args):
        return self.request

    def sendall(self, data):
        self.response.extend(data)


class NativeServerTests(unittest.TestCase):
    def request(self, backend, method="GET", path="/commerce/catalog", headers=(), body=b"", host="127.0.0.1:54621"):
        request = (f"{method} {path} HTTP/1.1\r\nHost: {host}\r\n"
                   + "".join(f"{k}: {v}\r\n" for k, v in headers) + "\r\n").encode() + body
        sock = MemorySocket(request)
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            server.handler_for(backend)(sock, ("127.0.0.1", 12345), Mock())
        head, raw = bytes(sock.response).split(b"\r\n\r\n", 1)
        lines = head.decode().split("\r\n")
        fields = dict(line.split(": ", 1) for line in lines[1:])
        self.assertEqual(fields["Cache-Control"], "no-store")
        self.assertFalse(any(k.lower().startswith("access-control-") for k in fields))
        self.assertEqual(output.getvalue(), "")
        return int(lines[0].split()[1]), json.loads(raw), fields

    def test_real_backend_auth_origin_and_namespace_are_preserved(self):
        with tempfile.TemporaryDirectory() as tmp:
            original = Path(tmp)/"original.json"
            first = RevenueCatBackend(api_key="test_fixture_public_key", identity_path=original,
                allowed_origins=["http://127.0.0.1:54621"])
            before = original.read_bytes()
            fresh = RevenueCatBackend(api_key="test_fixture_public_key", identity_path=Path(tmp)/"fresh.json",
                allowed_origins=["http://127.0.0.1:54621"])
            self.assertEqual(original.read_bytes(), before)
            self.assertTrue(set(first._accounts.values()).isdisjoint(fresh._accounts.values()))
            code, config, _ = self.request(fresh, path="/revenuecat/config?account=A")
            self.assertEqual(code, 200)
            self.assertEqual(config["account"], "A")
            self.assertEqual(self.request(fresh)[0], 401)
            auth = ("Authorization", "Bearer " + config["session_token"])
            self.assertEqual(self.request(fresh, headers=[auth])[0], 200)
            self.assertEqual(self.request(fresh, headers=[auth, ("Origin", "http://evil.invalid")])[0], 403)
            self.assertEqual(self.request(fresh, headers=[auth, ("X-Waddle-Test-Account", "B")])[0], 401)
            self.assertEqual(self.request(fresh, path="/private/config.json")[0], 404)

    def test_rejects_invalid_framing_without_reading_body_or_calling_backend(self):
        backend = Mock()
        cases = [([("Content-Length", "-1")], 400), ([('Content-Length', 'x')], 400),
                 ([("Content-Length", "1"), ("Content-Length", "1")], 400),
                 ([("Transfer-Encoding", "chunked")], 400),
                 ([("Content-Length", "8193")], 413),
                 ([("Content-Length", "9" * 5000)], 413)]
        for headers, expected in cases:
            with self.subTest(headers=headers[:1]):
                self.assertEqual(self.request(backend, "POST", headers=headers)[0], expected)
        backend.handle.assert_not_called()

    def test_invalid_truncated_and_nonobject_json_rejected(self):
        backend = Mock()
        for raw in (b"{secret", b"\xff", b"null", b"[]", b'"private"'):
            with self.subTest(raw=raw):
                code, payload, _ = self.request(backend, "POST", headers=[("Content-Length", str(len(raw)))], body=raw)
                self.assertEqual(code, 400)
                self.assertNotIn("private", json.dumps(payload))
        self.assertEqual(self.request(backend, "POST", headers=[("Content-Length", "10")], body=b"{}")[0], 400)
        backend.handle.assert_not_called()

    def test_body_at_limit_delegates_unchanged_to_existing_backend(self):
        backend = Mock(); backend.handle.return_value = (200, {"ok": True})
        body = b'{"product_id":"cozy_expedition"}'
        raw = body + b" " * (8192 - len(body))
        self.assertEqual(self.request(backend, "POST", path="/revenuecat/reconcile",
            headers=[("Content-Length", "8192")], body=raw)[0], 200)
        self.assertEqual(backend.handle.call_args.args[0:2], ("POST", "/revenuecat/reconcile"))
        self.assertEqual(backend.handle.call_args.args[3], {"product_id": "cozy_expedition"})

    def test_unexpected_backend_errors_and_unsupported_methods_do_not_echo_secrets(self):
        backend = Mock(); backend.handle.side_effect = ValueError("Bearer private-token test_private-key")
        code, payload, _ = self.request(backend, path="/revenuecat/config?secret=private-token")
        self.assertEqual((code, payload), (500, {"error": "local_request_failed"}))
        code, payload, _ = self.request(backend, "OPTIONS", path="/private-token")
        self.assertEqual((code, payload), (501, {"error": "invalid_http_request"}))

    def test_cli_binds_loopback_and_only_existing_backend_and_http_server_run(self):
        with patch.object(server, "load_test_key", return_value="test_fixture_public_key") as key, \
                patch.object(server, "RevenueCatBackend") as backend, patch.object(server, "NativeServer") as http, \
                patch("builtins.print"):
            self.assertEqual(server.main(["--config", "build/key.json", "--identities", "build/fresh.json"]), 0)
        key.assert_called_once_with(Path("build/key.json"))
        self.assertEqual(backend.call_args.kwargs, {"api_key": "test_fixture_public_key",
            "identity_path": Path("build/fresh.json"), "allowed_origins": ["http://127.0.0.1:54621"],
            "allow_android_emulator": False})
        self.assertEqual(http.call_args.args[0], ("127.0.0.1", 54621))
        http.return_value.serve_forever.assert_called_once_with()
        http.return_value.server_close.assert_called_once_with()

    def test_android_cli_uses_exact_emulator_host_and_keeps_loopback_binding(self):
        with tempfile.TemporaryDirectory() as tmp, \
                patch.object(server, "load_test_key", return_value="test_fixture_public_key"), \
                patch.object(server, "NativeServer") as http, patch("builtins.print"):
            identity = Path(tmp) / "fresh.json"
            self.assertEqual(server.main(["--config", "build/key.json", "--identities", str(identity),
                                          "--port", "54622", "--android-emulator"]), 0)
            self.assertEqual(http.call_args.args[0], ("127.0.0.1", 54622))
            # Exercise the actual handler/backend wired by main, not a mocked policy.
            handler = http.call_args.args[1]
            backend = next(cell.cell_contents for cell in handler._dispatch.__closure__
                           if isinstance(cell.cell_contents, RevenueCatBackend))
            code, config, _ = self.request(backend, path="/revenuecat/config?account=A", host="10.0.2.2:54622")
            self.assertEqual(code, 200)
            auth = ("Authorization", "Bearer " + config["session_token"])
            self.assertEqual(self.request(backend, host="10.0.2.2:54622", headers=[auth])[0], 200)
            self.assertEqual(self.request(backend, host="10.0.2.2:54622")[0], 401)
            self.assertEqual(self.request(backend, host="10.0.2.2:54622", headers=[auth, ("X-Waddle-Test-Account", "B")])[0], 401)
            for host in ("10.0.2.2:54621", "10.0.2.3:54622", "192.168.1.2:54622"):
                self.assertEqual(self.request(backend, path="/revenuecat/config", host=host)[0], 403)
            self.assertEqual(self.request(backend, path="/revenuecat/config", host="10.0.2.2:54622",
                headers=[("Origin", "http://127.0.0.1:54622")])[0], 403)

    def test_default_http_handler_rejects_android_host(self):
        with tempfile.TemporaryDirectory() as tmp:
            backend = RevenueCatBackend(api_key="test_fixture_public_key", identity_path=Path(tmp)/"old.json",
                allowed_origins=["http://127.0.0.1:54621"])
            self.assertEqual(self.request(backend, path="/revenuecat/config", host="10.0.2.2:54621")[0], 403)

    def test_invalid_port_fails_before_loading_credentials_or_creating_identities(self):
        for port in ("0", "1023", "65536"):
            with patch.object(server, "load_test_key") as key, patch.object(server, "RevenueCatBackend") as backend, \
                    patch("sys.stderr"), self.assertRaises(SystemExit):
                server.main(["--config", "build/key.json", "--identities", "build/fresh.json", "--port", port])
            key.assert_not_called(); backend.assert_not_called()

    def test_startup_and_http_thread_errors_are_fixed_scalar_messages(self):
        output = io.StringIO()
        with patch.object(server, "load_test_key", side_effect=ValueError("private-key")), \
                contextlib.redirect_stderr(output):
            self.assertEqual(server.main(["--config", "build/key.json", "--identities", "build/fresh.json"]), 1)
            server.NativeServer.handle_error(None, None, None)
        self.assertNotIn("private-key", output.getvalue())
        self.assertEqual(len(output.getvalue().splitlines()), 2)


if __name__ == "__main__":
    unittest.main()
