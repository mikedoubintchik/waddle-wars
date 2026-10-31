#!/usr/bin/env python3
"""Destructive-boundary checks for local QA cache retirement."""
import hashlib
import tempfile
import unittest
from pathlib import Path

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
