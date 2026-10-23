#!/usr/bin/env python3
"""Destructive-boundary checks for local QA cache retirement."""
import hashlib
import tempfile
import unittest
from pathlib import Path
import zipfile

from retire_visual_cache import apply_plan, plan


class RetirementSafetyTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve()
        self.old = self.root / "qa_shots/old"
        self.keep = self.root / "qa_shots/current"
        self.old.mkdir(parents=True)
        self.keep.mkdir()
        self.file = self.old / "original.png"
        self.file.write_bytes(b"original capture bytes")
        self.sha = hashlib.sha256(self.file.read_bytes()).hexdigest()
        self.index = {"status": "content_readback_verified", "objects": {
            self.sha: {"bytes": self.file.stat().st_size}}}

    def make_plan(self):
        return plan(self.root, [self.old], [self.keep], [self.root / "qa_shots"], self.index)

    def add_verified_bundle(self):
        # Match the published index's list-of-records schema. Local names need
        # not match Drive names; only exact bytes establish bundle identity.
        path = self.old / "renamed-download.zip"
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("original.png", self.file.read_bytes())
        data = path.read_bytes()
        sha = hashlib.sha256(data).hexdigest()
        bundle = {"key": "archive-part01.zip", "name": "archive-part01.zip",
                  "mime_type": "application/zip", "sha256": sha, "bytes": len(data),
                  "drive_id": "verified-drive-bundle-id",
                  "readback_sha256": sha, "readback_bytes": len(data),
                  "verification": "raw_download_sha256_and_byte_count"}
        self.index["bundles"] = [bundle]
        return path, bundle

    def assert_bundle_rejected(self, path):
        with self.assertRaisesRegex(ValueError, "Unpreserved file"):
            self.make_plan()
        self.assertTrue(path.exists())
        self.assertTrue(self.file.exists())

    def test_exact_verified_whole_bundle_allowed(self):
        path, _ = self.add_verified_bundle()
        value = self.make_plan()
        records = {item["path"]: item for item in value["files"]}
        self.assertEqual(value["file_count"], 2)
        self.assertEqual(records[str(path)]["preservation"], "verified_drive_bundle")
        self.assertEqual(records[str(self.file)]["preservation"], "verified_drive_object")
        self.assertTrue(path.exists())  # Planning remains non-destructive.

    def test_bundle_missing_required_proof_rejected(self):
        for field in ("sha256", "bytes", "drive_id", "readback_sha256",
                      "readback_bytes", "verification"):
            with self.subTest(field=field):
                path, bundle = self.add_verified_bundle()
                del bundle[field]
                self.assert_bundle_rejected(path)

    def test_bundle_mismatched_readback_rejected(self):
        for field, value in (("readback_sha256", "0" * 64), ("readback_bytes", -1)):
            with self.subTest(field=field):
                path, bundle = self.add_verified_bundle()
                bundle[field] = value
                self.assert_bundle_rejected(path)

    def test_bundle_without_nonempty_drive_id_rejected(self):
        for drive_id in (None, "", " \t", True, ["not-a-drive-id"]):
            with self.subTest(drive_id=drive_id):
                path, bundle = self.add_verified_bundle()
                bundle["drive_id"] = drive_id
                self.assert_bundle_rejected(path)

    def test_bundle_without_explicit_raw_verification_rejected(self):
        for verification in ("content_readback_verified", "member_coverage_verified",
                             "fresh_raw_download_SHA256_size_and_all_ZIP_members"):
            with self.subTest(verification=verification):
                path, bundle = self.add_verified_bundle()
                bundle["verification"] = verification
                self.assert_bundle_rejected(path)

    def test_bundle_size_must_match_local_bytes(self):
        path, bundle = self.add_verified_bundle()
        bundle["bytes"] += 1
        bundle["readback_bytes"] = bundle["bytes"]
        self.assert_bundle_rejected(path)

    def test_bundle_sizes_require_integer_byte_counts(self):
        for field in ("bytes", "readback_bytes"):
            with self.subTest(field=field):
                path, bundle = self.add_verified_bundle()
                bundle[field] = float(bundle[field])
                self.assert_bundle_rejected(path)

    def test_member_coverage_does_not_preserve_whole_bundle(self):
        path, _ = self.add_verified_bundle()
        del self.index["bundles"]
        self.assert_bundle_rejected(path)

    def test_same_bundle_name_does_not_preserve_unindexed_bytes(self):
        path, bundle = self.add_verified_bundle()
        bundle["name"] = bundle["key"] = path.name
        with zipfile.ZipFile(path, "a") as archive:
            archive.comment = b"different ZIP bytes, identical original member"
        self.assert_bundle_rejected(path)

    def test_unverified_bundle_record_does_not_block_preserved_originals(self):
        self.index["bundles"] = [{"sha256": "0" * 64, "bytes": 100,
                                  "drive_id": "older-bundle-id",
                                  "verification": "content_readback_verified"}]
        self.assertEqual(self.make_plan()["file_count"], 1)

    def test_changed_bundle_prevents_all_deletion(self):
        path, _ = self.add_verified_bundle()
        value = self.make_plan()
        path.write_bytes(b"changed after frozen plan")
        with self.assertRaisesRegex(ValueError, "changed"):
            apply_plan(value)
        self.assertTrue(self.file.exists())
        self.assertTrue(path.exists())

    def test_only_explicit_retired_tree_removed(self):
        (self.keep / "save.json").write_bytes(b"must survive")
        apply_plan(self.make_plan())
        self.assertFalse(self.old.exists())
        self.assertEqual((self.keep / "save.json").read_bytes(), b"must survive")

    def test_unknown_original_prevents_all_deletion(self):
        (self.old / "unique.mov").write_bytes(b"not archived")
        with self.assertRaisesRegex(ValueError, "Unpreserved"):
            self.make_plan()
        self.assertTrue(self.file.exists())

    def test_live_incoming_link_blocks_retirement(self):
        (self.keep / "still-in-use.png").symlink_to(self.file)
        with self.assertRaisesRegex(ValueError, "Live dependency"):
            self.make_plan()

    def test_changed_file_prevents_all_deletion(self):
        value = self.make_plan()
        self.file.write_bytes(b"new evidence")
        with self.assertRaisesRegex(ValueError, "changed"):
            apply_plan(value)
        self.assertTrue(self.file.exists())

    def test_symlink_root_cannot_redirect_cleanup(self):
        alias = self.root / "qa_shots/alias"
        alias.symlink_to(self.old, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "real directories"):
            plan(self.root, [alias], [self.keep], [], self.index)

    def test_runtime_tree_cannot_be_retired(self):
        runtime = self.root / "assets"
        runtime.mkdir()
        with self.assertRaisesRegex(ValueError, "below qa_shots"):
            plan(self.root, [runtime], [self.keep], [], self.index)

    def test_retained_tree_cannot_be_inside_retired_tree(self):
        child = self.old / "current"
        child.mkdir()
        with self.assertRaisesRegex(ValueError, "overlaps retained"):
            plan(self.root, [self.old], [child], [], self.index)

    def test_outgoing_link_does_not_delete_source(self):
        source = self.root / "source.blend"
        source.write_bytes(b"authored source")
        (self.old / "source.blend").symlink_to(source)
        apply_plan(self.make_plan())
        self.assertEqual(source.read_bytes(), b"authored source")


if __name__ == "__main__":
    unittest.main()
