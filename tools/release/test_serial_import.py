"""Isolated import scheduling/restoration contracts; no Godot or network."""
import hashlib
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from serial_import import _setting, isolated_serial_import, run_import


class SerialImportTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="waddle-serial-import-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.source = self.root / "source"
        self.project = self.root / "copy"
        self.source.mkdir()
        self.project.mkdir()
        self.original = b'config_version=5\r\n[application]\r\nconfig/name="Synthetic"\r\n[rendering]\r\nrenderer/rendering_method="mobile"\r\n'
        (self.source / "project.godot").write_bytes(self.original)
        self.settings = self.project / "project.godot"
        self.settings.write_bytes(self.original)
        self.receipt = self.root / "receipt.json"
        self.font = self.project / "synthetic.ttf.import"
        self.font.write_bytes(b"hinting=3\nsubpixel_positioning=4\n")

    def apply(self, **kwargs):
        return isolated_serial_import(self.project, self.source, self.receipt, **kwargs)

    def read_receipt(self):
        return json.loads(self.receipt.read_text())

    def assert_restored(self):
        self.assertEqual(self.settings.read_bytes(), self.original)
        self.assertEqual((self.source / "project.godot").read_bytes(), self.original)
        self.assertEqual(self.font.read_bytes(), b"hinting=3\nsubpixel_positioning=4\n")
        record = self.read_receipt()
        self.assertTrue(record["restored"])
        self.assertEqual(record["original_project_sha256"], record["restored_project_sha256"])
        self.assertFalse((self.project / "override.cfg").exists())

    def test_success_restores_exact_bytes_and_records_tool_identity(self):
        with self.apply() as record:
            self.assertIn(b"import/use_multiple_threads=false\r\n", self.settings.read_bytes())
            self.assertEqual(record["state"], "running")
        self.assert_restored()
        record = self.read_receipt()
        self.assertEqual(record["state"], "completed")
        self.assertEqual(record["tool_sha256"], hashlib.sha256(Path(__file__).with_name("serial_import.py").read_bytes()).hexdigest())

    def test_existing_setting_restored_and_unrelated_settings_unchanged(self):
        self.original += b'[editor]\r\nimport/use_multiple_threads=true\r\nexport/convert_text_resources_to_binary=true\r\n'
        self.settings.write_bytes(self.original)
        (self.source / "project.godot").write_bytes(self.original)
        with self.apply():
            self.assertEqual(self.settings.read_bytes(), self.original.replace(b"import/use_multiple_threads=true", b"import/use_multiple_threads=false"))
        self.assert_restored()

    def test_user_identity_only_temporary(self):
        with self.apply(user_dir_name="WaddleWarsNativeImport/synthetic"):
            content = self.settings.read_bytes()
            self.assertIn(b'config/custom_user_dir_name="WaddleWarsNativeImport/synthetic"', content)
            self.assertIn(b"config/use_custom_user_dir=true", content)
        self.assert_restored()

    def test_child_failure_records_failed_and_restores(self):
        with self.apply() as record:
            record["exit_code"] = -11
        self.assertEqual(self.read_receipt()["state"], "failed")
        self.assert_restored()

    def test_exception_and_keyboard_interrupt_restore(self):
        for error in (ValueError("fixture failure"), KeyboardInterrupt(), SystemExit(143)):
            with self.subTest(error=type(error).__name__):
                self.receipt = self.root / (type(error).__name__ + ".json")
                with self.assertRaises(type(error)):
                    with self.apply():
                        raise error
                self.assert_restored()
                self.assertEqual(self.read_receipt()["state"], "failed" if isinstance(error, ValueError) else "interrupted")

    def test_signal_handlers_restored_after_context(self):
        before = {s: signal.getsignal(s) for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)}
        with self.apply():
            self.assertTrue(all(signal.getsignal(s) != handler for s, handler in before.items()))
        self.assertEqual(before, {s: signal.getsignal(s) for s in before})

    def test_source_project_cannot_be_modified(self):
        with self.assertRaisesRegex(ValueError, "isolated"):
            with isolated_serial_import(self.source, self.source, self.receipt):
                self.fail("must not enter")
        self.assertEqual((self.source / "project.godot").read_bytes(), self.original)
        self.assertFalse(self.receipt.exists())

    def test_git_checkout_cannot_be_modified(self):
        (self.project / ".git").write_text("gitdir: synthetic")
        with self.assertRaisesRegex(ValueError, "isolated"):
            with self.apply():
                self.fail("must not enter")
        self.assertEqual(self.settings.read_bytes(), self.original)

    def test_symlink_and_hardlink_to_source_rejected(self):
        for link in ("symbolic", "hard"):
            with self.subTest(link=link):
                self.settings.unlink()
                if link == "symbolic":
                    self.settings.symlink_to(self.source / "project.godot")
                else:
                    os.link(self.source / "project.godot", self.settings)
                with self.assertRaisesRegex(ValueError, "isolated"):
                    with self.apply():
                        self.fail("must not enter")
                self.assertEqual((self.source / "project.godot").read_bytes(), self.original)

    def test_existing_override_rejected_without_changes(self):
        (self.project / "override.cfg").write_text("existing owner override")
        with self.assertRaisesRegex(ValueError, "override.cfg"):
            with self.apply():
                self.fail("must not enter")
        self.assertEqual(self.settings.read_bytes(), self.original)
        self.assertEqual((self.project / "override.cfg").read_text(), "existing owner override")

    def test_prior_receipt_never_overwritten(self):
        self.receipt.write_text("prior attempt")
        with self.assertRaises(FileExistsError):
            with self.apply():
                self.fail("must not enter")
        self.assertEqual(self.settings.read_bytes(), self.original)
        self.assertEqual(self.receipt.read_text(), "prior attempt")

    def test_receipt_in_exported_project_rejected(self):
        with self.assertRaisesRegex(ValueError, "outside"):
            with isolated_serial_import(self.project, self.source, self.project / "receipt.json"):
                self.fail("must not enter")
        self.assertEqual(self.settings.read_bytes(), self.original)

    def test_invalid_user_directory_and_ambiguous_settings_rejected(self):
        with self.assertRaisesRegex(ValueError, "user directory"):
            with self.apply(user_dir_name='bad"name'):
                self.fail("must not enter")
        for extra in (b"[editor]\n[editor]\n", b"[editor]\nimport/use_multiple_threads=true\nimport/use_multiple_threads=false\n"):
            self.settings.write_bytes(self.original + extra)
            with self.assertRaisesRegex(ValueError, "Ambiguous"):
                with self.apply():
                    self.fail("must not enter")
            self.assertEqual(self.settings.read_bytes(), self.original + extra)

    def test_missing_newline_after_section_is_supported(self):
        self.assertEqual(_setting(b"[editor]", b"editor", b"import/use_multiple_threads", b"false"),
                         b"[editor]\nimport/use_multiple_threads=false\n")

    def test_command_must_match_isolated_import(self):
        bad = [[], ["fixture", "--import"], ["fixture", "--path", str(self.source), "--import"],
               ["fixture", "--path", str(self.project), "--import", "--export-release"],
               ["fixture", "--path", str(self.project), "--import", "--import"]]
        with patch("serial_import.subprocess.run") as run:
            for command in bad:
                with self.subTest(command=command), self.assertRaises(ValueError):
                    run_import(command, self.project, self.source, self.receipt)
            run.assert_not_called()
        self.assertEqual(self.settings.read_bytes(), self.original)

    def test_missing_executable_and_timeout_restore(self):
        command = ["synthetic-engine", "--path", str(self.project), "--import"]
        for error in (FileNotFoundError("fixture"), subprocess.TimeoutExpired(command, 1)):
            with self.subTest(error=type(error).__name__):
                self.receipt = self.root / (type(error).__name__ + ".json")
                with patch("serial_import.subprocess.run", side_effect=error), self.assertRaises(type(error)):
                    run_import(command, self.project, self.source, self.receipt)
                self.assert_restored()

    def test_real_child_signals_restore_before_exit(self):
        # A Python fixture signals the adapter, not Godot. subprocess.run must
        # stop/reap that child before the context restores project settings.
        adapter = Path(__file__).with_name("serial_import.py")
        for signum in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            with self.subTest(signal=signum):
                self.receipt = self.root / f"signal-{signum}.json"
                script = f'import os,time; os.kill(os.getppid(), {signum}); time.sleep(30)'
                command = [sys.executable, str(adapter), "--project", str(self.project),
                           "--source-project", str(self.source), "--receipt", str(self.receipt), "--",
                           sys.executable, "-c", script, "--path", str(self.project), "--import"]
                result = subprocess.run(command, capture_output=True, text=True, timeout=10)
                self.assertEqual(result.returncode, 128 + signum, result.stderr)
                self.assert_restored()
                self.assertEqual(self.read_receipt()["state"], "interrupted")
                self.assertEqual(self.read_receipt()["signal"], signum)


if __name__ == "__main__":
    unittest.main()
