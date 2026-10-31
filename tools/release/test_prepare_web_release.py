"""Production channel isolation; no engine, network, signing or real builds."""
import hashlib
from pathlib import Path
import shutil
import tempfile
import unittest

import native_release as channels
from prepare_web_release import stamp_production_leaderboard


class WebLeaderboardChannelTests(unittest.TestCase):
    def test_production_stamp_changes_only_prepared_copy_and_binds_project_hash(self):
        with tempfile.TemporaryDirectory(prefix="ww-web-channel-") as folder:
            base = Path(folder)
            source, prepared = base / "source", base / "prepared"
            source.mkdir()
            prepared.mkdir()
            original = '[application]\nconfig/name="Waddle Wars"\n[leaderboard]\nenvironment="staging"\n'
            (source / "project.godot").write_text(original)
            shutil.copy2(source / "project.godot", prepared / "project.godot")
            receipt = stamp_production_leaderboard(prepared)
            self.assertEqual((source / "project.godot").read_text(), original)
            self.assertEqual(channels.project_leaderboard_environment(prepared), "production")
            self.assertEqual(receipt["leaderboard_distribution_role"], "public_release")
            self.assertEqual(receipt["project_release_sha256"], hashlib.sha256((prepared / "project.godot").read_bytes()).hexdigest())
            with self.assertRaisesRegex(ValueError, "channel promotion refused"):
                channels.verify_leaderboard_distribution(receipt, "internal_testing")

    def test_ambiguous_feature_override_is_refused_instead_of_published(self):
        with tempfile.TemporaryDirectory(prefix="ww-web-channel-") as folder:
            project = Path(folder)
            original = '[leaderboard]\nenvironment="staging"\nenvironment.web="production"\n'
            (project / "project.godot").write_text(original)
            with self.assertRaises(ValueError):
                stamp_production_leaderboard(project)
            self.assertEqual((project / "project.godot").read_text(), original)


if __name__ == "__main__":
    unittest.main()
