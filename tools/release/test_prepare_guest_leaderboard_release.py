#!/usr/bin/env python3
"""Scoped staging-v2 preparation keeps deployed guest Worker as exact base."""
import importlib.util
import json
from pathlib import Path
import re
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location(
    "prepare_guest_leaderboard_release", Path(__file__).with_name("prepare_guest_leaderboard_release.py"))
PREP = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PREP)
class StagingV2Preparation(unittest.TestCase):
    def fixture(self, directory):
        source = Path(directory) / "deployed.mjs"
        source.write_text("export default { async fetch() { return new Response('{}'); } };\n")
        version = "fixture-deployed-version"
        deployment = Path(directory) / "deployment.json"
        deployment.write_text(json.dumps({"state": "deployed_read_verified", "version_id": version,
                                          "candidate_sha256": PREP.digest(source.read_bytes())}))
        return source, deployment, version

    def test_exact_deployed_bundle_only_plus_access_guard(self):
        with tempfile.TemporaryDirectory(prefix="ww-staging-prep-") as temporary:
            source, deployment, version = self.fixture(temporary)
            output = Path(temporary) / "candidate"
            with patch.object(PREP, "DEPLOYED_GUEST_BUNDLE_SHA256", PREP.digest(source.read_bytes())), \
                    patch.object(PREP, "DEPLOYED_GUEST_VERSION", version):
                receipt = PREP.prepare_staging_v2(source, output, deployment_receipt=deployment)
                with self.assertRaisesRegex(ValueError, "already exists"):
                    PREP.prepare_staging_v2(source, output, deployment_receipt=deployment)
            self.assertEqual(receipt["status"], "prepared_not_deployed")
            self.assertEqual(receipt["source_version"], version)
            self.assertEqual(receipt["deployed_guest_bundle_sha256"], PREP.digest(source.read_bytes()))
            self.assertEqual((output / "base-worker.mjs").read_bytes(), source.read_bytes())
            self.assertEqual(receipt["existing_staging_and_production_mutations"], 0)
            self.assertEqual(receipt["required_secret_name"], "STAGING_TEST_ACCESS_SECRET")
            self.assertEqual(set(receipt["bundled_inputs"]), {str((output / name).resolve()) for name in
                ("entry.mjs", "base-worker.mjs", "staging_access.mjs")})
            self.assertEqual(receipt["bundle_sha256"], PREP.digest((output / "worker.mjs").read_bytes()))
            self.assertEqual(json.loads((output / "preparation.json").read_text()), receipt)

    def test_changed_or_unproven_live_source_rejected_before_output(self):
        with tempfile.TemporaryDirectory(prefix="ww-staging-prep-") as temporary:
            source, deployment, version = self.fixture(temporary)
            source = Path(temporary) / "changed.mjs"
            source.write_text("export default {}; // changed\n")
            output = Path(temporary) / "candidate"
            with patch.object(PREP, "DEPLOYED_GUEST_BUNDLE_SHA256", "0" * 64), \
                    patch.object(PREP, "DEPLOYED_GUEST_VERSION", version):
                with self.assertRaisesRegex(ValueError, "hash mismatch"):
                    PREP.prepare_staging_v2(source, output, deployment_receipt=deployment)
            self.assertFalse(output.exists())


class GuestModuleContract(unittest.TestCase):
    def test_guest_module_keeps_scoped_imports_exports_and_20_char_name_budget(self):
        guest_path = ROOT / "leaderboard/src/guest_leaderboard.mjs"
        guest = guest_path.read_text()
        import_line = "import { CommerceError, sha256 } from './commerce_providers.mjs';"
        guest_body = PREP.replace_once(guest, import_line, "")
        self.assertIsNone(re.search(r"^import\b", guest_body, re.M))
        self.assertEqual(
            re.findall(r"^export async function (\w+)", guest_body, re.M),
            ["registerGuest", "guestScoreIdentity", "deleteGuest"],
        )
        self.assertNotIn("Penguin-${", guest)
        adj_block = re.search(r"const PENGUIN_ADJECTIVES = \[(.*?)\];", guest, re.S)
        noun_block = re.search(r"const PENGUIN_NOUNS = \[(.*?)\];", guest, re.S)
        self.assertIsNotNone(adj_block)
        self.assertIsNotNone(noun_block)
        adjectives = re.findall(r"'([A-Za-z]+)'", adj_block.group(1))
        nouns = re.findall(r"'([A-Za-z]+)'", noun_block.group(1))
        self.assertEqual(len(adjectives), 64)
        self.assertEqual(len(nouns), 64)
        self.assertEqual(len(set(adjectives)), 64)
        self.assertEqual(len(set(nouns)), 64)
        self.assertLessEqual(max(len(a) for a in adjectives) + max(len(n) for n in nouns) + 2, 20)


if __name__ == "__main__":
    unittest.main()
