import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
import zipfile

spec = importlib.util.spec_from_file_location("drive_state", Path(__file__).with_name("drive_snapshot_state.py"))
state = importlib.util.module_from_spec(spec)
spec.loader.exec_module(state)


class SnapshotStateTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.archive = self.root / "part-001.zip"
        self.member = b"original-image-bytes"
        with zipfile.ZipFile(self.archive, "w", zipfile.ZIP_DEFLATED) as archive:
            archive.writestr("gallery/original.png", self.member)
        self.job = {"key": self.archive.name, "local_path": str(self.archive), **state.fingerprint(self.archive),
                    "mime_type": "application/zip", "members": [{"logical_path": "gallery/original.png",
                    "sha256": state.hashlib.sha256(self.member).hexdigest(), "bytes": len(self.member)}]}
        self.plan = self.root / "plan.json"
        self.plan.write_text(json.dumps({"schema": 1, "snapshot_id": "fixture-v1", "bundles": [self.job]}))
        self.file = self.root / "state.json"

    def init(self):
        return state.initialize(self.file, self.plan, "folder123")

    def verify(self, key="part-001.zip"):
        job = json.loads(self.file.read_text())["jobs"][key]
        state.record(self.file, "attempt", key)
        state.record(self.file, "uploaded", key, drive_id="file_" + key.replace(".", "_"))
        return state.record(self.file, "verified", key, remote_sha256=job["sha256"], remote_bytes=job["bytes"],
                            parent_id="folder123", remote_name=job["key"], remote_mime=job["mime_type"])

    def test_plan_replay_idempotent_and_conflict_rejected(self):
        first = self.init()
        self.assertEqual(first, self.init())
        with self.assertRaisesRegex(ValueError, "different immutable plan"):
            state.initialize(self.file, self.plan, "another_folder")

    def test_local_mutation_and_wrong_member_rejected(self):
        self.archive.write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "Local bytes changed"):
            self.init()
        self.job.update(state.fingerprint(self.archive))
        self.plan.write_text(json.dumps({"schema": 1, "snapshot_id": "fixture-v1", "bundles": [self.job]}))
        with self.assertRaises(zipfile.BadZipFile):
            self.init()

    def test_member_manifest_must_match_actual_bytes_and_entries(self):
        self.job["members"][0]["sha256"] = "0" * 64
        self.plan.write_text(json.dumps({"schema": 1, "snapshot_id": "fixture-v1", "bundles": [self.job]}))
        with self.assertRaisesRegex(ValueError, "member hash"):
            self.init()

    def test_uncertain_upload_blocks_retry_but_can_record_reconciled_id(self):
        self.init()
        state.record(self.file, "attempt", self.job["key"])
        state.record(self.file, "failed", self.job["key"], outcome="unknown")
        with self.assertRaisesRegex(ValueError, "Reconcile"):
            state.record(self.file, "attempt", self.job["key"])
        state.record(self.file, "uploaded", self.job["key"], drive_id="reconciled_id")
        with self.assertRaisesRegex(ValueError, "Immutable Drive ID"):
            state.record(self.file, "uploaded", self.job["key"], drive_id="different_id")

    def test_remote_hash_and_parent_must_match_after_id_persisted(self):
        self.init()
        args = {"remote_sha256": self.job["sha256"], "remote_bytes": self.job["bytes"], "parent_id": "folder123",
                "remote_name": self.job["key"], "remote_mime": "application/zip"}
        with self.assertRaisesRegex(ValueError, "Persist returned ID"):
            state.record(self.file, "verified", self.job["key"], **args)
        state.record(self.file, "attempt", self.job["key"])
        state.record(self.file, "uploaded", self.job["key"], drive_id="file123")
        for changes in [{"remote_sha256": "0" * 64}, {"parent_id": "wrong"}, {"remote_bytes": 1}]:
            with self.assertRaises(ValueError):
                state.record(self.file, "verified", self.job["key"], **(args | changes))
        self.assertEqual(json.loads(self.file.read_text())["jobs"][self.job["key"]]["status"], "uploaded")

    def test_current_blocked_until_immutable_receipt_readback(self):
        self.init()
        with self.assertRaises(ValueError):
            state.seal(self.file, self.root / "receipt-v1.json")
        self.verify()
        receipt = state.seal(self.file, self.root / "receipt-v1.json")
        self.assertEqual(receipt, state.seal(self.file, self.root / "receipt-v1.json"))
        with self.assertRaisesRegex(ValueError, "CURRENT blocked"):
            state.current_ready(json.loads(self.file.read_text()))
        self.verify("__receipt__")
        self.assertTrue(state.current_ready(json.loads(self.file.read_text()))["current_ready"])
        self.assertNotIn("local_path", json.loads((self.root / "receipt-v1.json").read_text())["files"][0])

    def test_bundle_limit_and_unsafe_member_paths_rejected(self):
        self.job["bytes"] = state.MAX_BUNDLE_BYTES + 1
        self.plan.write_text(json.dumps({"schema": 1, "snapshot_id": "fixture-v1", "bundles": [self.job]}))
        with self.assertRaisesRegex(ValueError, "60 MB"):
            self.init()
        with self.assertRaisesRegex(ValueError, "Unsafe"):
            state.safe_member({"logical_path": "../escape.png", "sha256": "0" * 64, "bytes": 1})


if __name__ == "__main__":
    unittest.main()
