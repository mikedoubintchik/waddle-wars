#!/usr/bin/env python3
"""Tests for hash-verified warm import seeding and opt-in Android Gradle speedups."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))

import build_android_debug as android_debug
import build_android_upload as android_upload
import build_native
import warm_import_seed


class WarmImportSeedTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.origin = self.root / "origin"
        self.project = self.root / "candidate/project"
        (self.origin / ".godot/imported").mkdir(parents=True)
        (self.origin / "assets").mkdir(parents=True)
        (self.project / "assets").mkdir(parents=True)

        self.rel = "assets/hero.png"
        self.src_bytes = b"png-payload-1"
        self.import_bytes = (
            f'source_file="res://{self.rel}"\n'
            'dest_files=["res://.godot/imported/hero.ctex"]\n'
        ).encode()
        self.out_bytes = b"compiled-texture-payload"

        (self.project / self.rel).write_bytes(self.src_bytes)
        (self.project / (self.rel + ".import")).write_bytes(self.import_bytes)
        (self.origin / self.rel).write_bytes(self.src_bytes)
        (self.origin / (self.rel + ".import")).write_bytes(self.import_bytes)

        uri = f"res://{self.rel}".encode()
        src_md5 = hashlib.md5(self.src_bytes).hexdigest()
        dest_md5 = hashlib.md5(self.out_bytes).hexdigest()
        self.md5_name = f"hero.png-{hashlib.md5(uri).hexdigest()}.md5"
        (self.origin / ".godot/imported/hero.ctex").write_bytes(self.out_bytes)
        (self.origin / ".godot/imported" / self.md5_name).write_text(
            f'source_md5="{src_md5}"\ndest_md5="{dest_md5}"\n'
        )
        self.prepared = {
            self.rel: hashlib.sha256(self.src_bytes).hexdigest(),
            self.rel + ".import": hashlib.sha256(self.import_bytes).hexdigest(),
        }

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_seeds_verified_matching_asset_and_writes_receipt(self) -> None:
        receipt_path = self.root / "candidate/logs/warm-import-seed.json"
        summary = warm_import_seed.seed_verified_imports(
            self.project, [self.origin], self.prepared, receipt_path)
        self.assertEqual(summary["seeded"], 1)
        self.assertEqual(summary["cold_count"], 0)
        self.assertTrue(summary["full_engine_import_required"])
        self.assertEqual((self.project / ".godot/imported/hero.ctex").read_bytes(), self.out_bytes)
        self.assertTrue((self.project / ".godot/imported" / self.md5_name).is_file())
        self.assertEqual(json.loads(receipt_path.read_text())["seeded"], 1)

    def test_mismatched_import_spec_hash_falls_back_to_cold(self) -> None:
        (self.origin / (self.rel + ".import")).write_bytes(self.import_bytes + b"#drift\n")
        summary = warm_import_seed.seed_verified_imports(self.project, [self.origin], self.prepared)
        self.assertEqual(summary["seeded"], 0)
        self.assertEqual(summary["uncached_reimport"], [self.rel])
        self.assertFalse((self.project / ".godot/imported/hero.ctex").exists())

    def test_corrupt_cached_output_dest_md5_falls_back_to_cold(self) -> None:
        (self.origin / ".godot/imported/hero.ctex").write_bytes(b"corrupted-texture")
        summary = warm_import_seed.seed_verified_imports(self.project, [self.origin], self.prepared)
        self.assertEqual(summary["seeded"], 0)
        self.assertEqual(summary["uncached_reimport"], [self.rel])
        self.assertFalse((self.project / ".godot/imported/hero.ctex").exists())

    def test_rejects_symlink_origin(self) -> None:
        link = self.root / "origin-link"
        link.symlink_to(self.origin)
        with self.assertRaisesRegex(ValueError, "non-symlink directory"):
            warm_import_seed.seed_verified_imports(self.project, [link], self.prepared)


class GradleSpeedupOptionsTests(unittest.TestCase):
    def test_bounded_properties_default_keeps_historical_limits(self) -> None:
        props = android_debug.bounded_properties("org.gradle.jvmargs=-Xmx8000m\norg.gradle.parallel=true\n")
        self.assertIn("org.gradle.parallel=false\n", props)
        self.assertIn("org.gradle.workers.max=2\n", props)
        self.assertIn("org.gradle.jvmargs=-Xmx2048m\n", props)
        self.assertNotIn("org.gradle.caching=true", props)

    def test_bounded_properties_enables_parallel_caching_and_workers(self) -> None:
        props = android_debug.bounded_properties("org.gradle.jvmargs=-Xmx2048m\n", parallel=True, workers=6, caching=True)
        self.assertIn("org.gradle.parallel=true\n", props)
        self.assertIn("org.gradle.workers.max=6\n", props)
        self.assertIn("org.gradle.caching=true\n", props)
        self.assertIn("org.gradle.jvmargs=-Xmx3072m\n", props)

    def test_bounded_properties_rejects_out_of_range_workers(self) -> None:
        with self.assertRaisesRegex(ValueError, "between 1 and 16"):
            android_debug.bounded_properties("", workers=0)

    def test_cli_flags_present_on_build_scripts(self) -> None:
        self.assertIn("--seed-imports-from", build_native.Path(__file__).with_name("build_native.py").read_text())
        upload_text = Path(android_upload.__file__).read_text()
        for flag in ("--seed-imports-from", "--gradle-cache", "--gradle-workers", "--gradle-parallel"):
            self.assertIn(flag, upload_text)


if __name__ == "__main__":
    unittest.main()
