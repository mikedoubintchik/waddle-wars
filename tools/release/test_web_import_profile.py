#!/usr/bin/env python3
"""No-engine regression tests for audited, isolated Web import application."""
import copy
import hashlib
import importlib.util
import json
from pathlib import Path
import struct
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location("web_import_profile", Path(__file__).with_name("web_import_profile.py"))
profile_tool = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(profile_tool)


class ProfileTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="waddle-web-import-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.project = self.root / "copy"
        self.project.mkdir()
        (self.project / "project.godot").write_text("config_version=5\n")
        self.path = "assets/art/ui/menu/example.webp"
        self.source = self.project / self.path
        self.source.parent.mkdir(parents=True)
        self.source.write_bytes(b"test-source-bytes")
        self.sidecar = self.source.with_name(self.source.name + ".import")
        self.original = 'path="res://.godot/imported/example.ctex"\ncompress/mode=0\ncompress/lossy_quality=0.7\nmipmaps/generate=true\nprocess/size_limit=0\n'
        self.sidecar.write_text(self.original)
        self.payload = b"exact-admitted-import"
        self.profile = {"schema_version": 1,
                        "helper_sha256": profile_tool.sha(Path(profile_tool.__file__)),
                        "pack_memory_helper_sha256": profile_tool.sha(profile_tool.ROOT / "tools/release/web_pack_memory.py"),
                        "quality_gate": {"min_ssim": 0.995, "min_psnr_db": 35.0, "max_alpha_error": 0},
                        "max_pack_bytes": 220_000_000,
                        "assets": [{"path": self.path, "source_sha256": profile_tool.sha(self.source),
                                    "sampler_settings_sha256": hashlib.sha256(profile_tool.non_quality_settings(self.original).encode()).hexdigest(),
                                    "quality": 0.95, "mipmaps": True,
                                    "imported_path": ".godot/imported/example.ctex",
                                    "imported_sha256": hashlib.sha256(self.payload).hexdigest()}]}
        self.profile_path = self.root / "profile.json"
        self.save_profile()

    def save_profile(self):
        self.profile_path.write_text(json.dumps(self.profile))

    def apply(self):
        return profile_tool.apply_to_project(self.project, self.profile_path, self.root / "source")

    def pack(self, payload=None, name=".godot/imported/example.ctex", entries=None):
        payload = self.payload if payload is None else payload
        entries = {name: payload} if entries is None else entries
        directory = 40 + sum(len(value) for value in entries.values())
        data = struct.pack("<6I2Q", 0x43504447, 4, 4, 7, 1, 2, 40, directory) + b"".join(entries.values())
        data += struct.pack("<I", len(entries))
        offset = 0
        for name, payload in entries.items():
            name = name.encode()
            data += struct.pack("<I", len(name)) + name + struct.pack("<QQ", offset, len(payload)) + hashlib.md5(payload).digest() + struct.pack("<I", 0)
            offset += len(payload)
        pack = self.root / "sample.pck"
        pack.write_bytes(data)
        return pack

    def write_scope_fixture(self):
        # Real, unmocked scope validation with all reviewed IDs/paths/guards.
        # Small synthetic media use their own matching hashes, so this proves
        # validation uses the explicit source root rather than the tool checkout.
        source = self.root / "release-source"
        scope = json.loads((profile_tool.ROOT / "data/art/release_scope.json").read_text())
        pins = {}
        for row in scope["exclusions"]:
            path = source / row["path"]
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("synthetic release scope: " + row["path"])
            row["sha256"] = pins[row["id"]] = profile_tool.sha(path)
        for family in {row["family"] for row in scope["exclusions"]}:
            name = f"data/art/fragments/{family}.json"
            fragment = json.loads((profile_tool.ROOT / name).read_text())
            for row in fragment["runtime_assets"]:
                if row["id"] in pins:
                    row["sha256"] = pins[row["id"]]
            target = source / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(json.dumps(fragment))
        for guard in scope["guarded_sources"]:
            target = source / guard["path"]
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes((profile_tool.ROOT / guard["path"]).read_bytes())
            guard["sha256"] = profile_tool.sha(target)
        (source / "data/art/release_scope.json").write_text(json.dumps(scope))
        excluded = copy.deepcopy(self.profile["assets"][0])
        excluded["path"] = "assets/art/ui/menu/achievement_fish_badge_exact_v1.webp"
        excluded["source_sha256"] = profile_tool.sha(source / excluded["path"])
        # Deliberately atypical: exact profile payload must still be rejected
        # if packed, independently of the standard Godot importer-name pattern.
        excluded["imported_path"] = ".godot/imported/scoped-profile.ctex"
        self.profile["assets"].append(excluded)
        self.profile["assets"].sort(key=lambda row: row["path"])
        self.save_profile()
        return source, scope, excluded

    def test_only_two_compression_fields_change_and_reapply_is_idempotent(self):
        receipt = self.apply()
        after = self.sidecar.read_bytes()
        self.assertIn(b"compress/mode=1", after)
        self.assertIn(b"compress/lossy_quality=0.95", after)
        self.assertEqual(profile_tool.non_quality_settings(after.decode()), profile_tool.non_quality_settings(self.original))
        self.assertEqual(self.source.read_bytes(), b"test-source-bytes")
        self.assertEqual(self.apply(), receipt)
        self.assertEqual(self.sidecar.read_bytes(), after)

    def test_primary_project_is_never_mutated(self):
        with self.assertRaisesRegex(ValueError, "isolated"):
            profile_tool.apply_to_project(self.project, self.profile_path, self.project)
        self.assertEqual(self.sidecar.read_text(), self.original)

    def test_source_change_fails_before_any_mutation(self):
        self.source.write_bytes(b"new art")
        with self.assertRaisesRegex(ValueError, "source changed"):
            self.apply()
        self.assertEqual(self.sidecar.read_text(), self.original)

    def test_mipmap_or_size_change_rejected(self):
        for before, after in [("generate=true", "generate=false"), ("size_limit=0", "size_limit=256")]:
            self.sidecar.write_text(self.original.replace(before, after))
            with self.assertRaisesRegex(ValueError, "sampler/import"):
                self.apply()

    def test_new_asset_requires_new_audit(self):
        self.source.with_name("new.webp").write_bytes(b"new")
        with self.assertRaisesRegex(ValueError, "inventory changed"):
            self.apply()

    def test_scope_and_helper_and_quality_cannot_be_relaxed(self):
        base = copy.deepcopy(self.profile)
        for change in [lambda p: p.update(helper_sha256="0" * 64),
                       lambda p: p.update(pack_memory_helper_sha256="0" * 64),
                       lambda p: p["quality_gate"].update(min_ssim=0.9),
                       lambda p: p["assets"][0].update(path="assets/art/ui/menu/../bad.webp"),
                       lambda p: p["assets"][0].update(path="assets/art/ui/menu/not-webp.png"),
                       lambda p: p["assets"][0].update(path="assets/art/ui/course_posters/aurora_ascent_wave1.png"),
                       lambda p: p["assets"][0].update(quality=0.5),
                       lambda p: p["assets"][0].update(quality=True),
                       lambda p: p.update(max_pack_bytes=451_000_000)]:
            self.profile = copy.deepcopy(base)
            change(self.profile)
            self.save_profile()
            with self.assertRaises(ValueError):
                self.apply()
        self.assertEqual(self.sidecar.read_text(), self.original)

    def test_export_symlink_cannot_escape(self):
        outside = self.root / "outside.webp"
        outside.write_bytes(self.source.read_bytes())
        self.source.unlink()
        self.source.symlink_to(outside)
        with self.assertRaisesRegex(ValueError, "inside isolated"):
            self.apply()

    def test_payload12_requires_complete_extension_before_mutation(self):
        for name in profile_tool.PAYLOAD12_PATHS:
            source = self.project / name
            source.parent.mkdir(parents=True, exist_ok=True)
            source.write_bytes(self.source.read_bytes())
            source.with_name(source.name + ".import").write_text(self.original)
            row = copy.deepcopy(self.profile["assets"][0])
            row["path"] = name
            self.profile["assets"].append(row)
        self.profile["assets"].sort(key=lambda row: row["path"])
        self.save_profile()
        self.assertEqual(self.apply()["profiled_textures"], 3)
        self.sidecar.write_text(self.original)
        self.profile["assets"] = [row for row in self.profile["assets"]
                                  if row["path"] != profile_tool.PAYLOAD12_PATHS[0]]
        self.save_profile()
        with self.assertRaisesRegex(ValueError, "both caught-background"):
            self.apply()
        self.assertEqual(self.sidecar.read_text(), self.original)

    def test_actual_pack_payload_matches_profile(self):
        result = profile_tool.verify_pack(self.pack(), self.profile_path)
        self.assertEqual(result["verified_textures"], 1)
        self.assertEqual(result["pack_entries"], 1)

    def test_changed_import_payload_rejected(self):
        with self.assertRaisesRegex(ValueError, "differs"):
            profile_tool.verify_pack(self.pack(b"wrong"), self.profile_path)

    def test_missing_import_rejected(self):
        with self.assertRaisesRegex(ValueError, "missing"):
            profile_tool.verify_pack(self.pack(name="another.ctex"), self.profile_path)

    def test_pack_budget_rejects_before_reading(self):
        self.profile["max_pack_bytes"] = 1
        self.save_profile()
        with self.assertRaisesRegex(ValueError, "exceeds audited budget"):
            profile_tool.verify_pack(self.pack(), self.profile_path)

    def test_partial_directory_rejected(self):
        pack = self.pack()
        pack.write_bytes(pack.read_bytes()[:39])
        with self.assertRaises((ValueError, struct.error)):
            profile_tool.verify_pack(pack, self.profile_path)

    def test_release_scope_accepts_only_exact_excluded_profile_rows(self):
        source, scope, excluded = self.write_scope_fixture()
        entries = {".godot/imported/example.ctex": self.payload,
                   "scripts/active.gdc": b"active", "data/example.json": b"{}"}
        result = profile_tool.verify_pack(self.pack(entries=entries), self.profile_path, release_scope_root=source)
        self.assertEqual(result["verified_textures"], 1)
        self.assertEqual(result["excluded_profile_paths"], [excluded["path"]])
        self.assertEqual(result["excluded_profile_textures"], 1)
        self.assertEqual(result["release_scope"]["excluded_originals"], len(scope["exclusions"]))
        self.assertEqual(result["release_scope"]["package_entries_checked"], 3)
        self.assertEqual(result["release_scope"]["scope_sha256"], profile_tool.sha(source / "data/art/release_scope.json"))
        self.assertEqual(result["release_scope"]["source_root"], str(source.resolve()))
        self.assertEqual(result["release_scope"]["helper_sha256"], profile_tool.sha(profile_tool.ROOT / "tools/art/release_scope.py"))
        self.assertTrue(result["release_scope"]["pass"])

    def test_default_still_requires_full_profile_even_when_scope_exists(self):
        self.write_scope_fixture()
        with self.assertRaisesRegex(ValueError, "Profiled Web texture missing"):
            profile_tool.verify_pack(self.pack(), self.profile_path)

    def test_release_scope_still_rejects_missing_or_changed_active_payload(self):
        source, _, _ = self.write_scope_fixture()
        for entries, error in [({"unrelated.file": b"present"}, "missing"),
                               ({".godot/imported/example.ctex": b"wrong"}, "differs")]:
            with self.subTest(error=error), self.assertRaisesRegex(ValueError, error):
                profile_tool.verify_pack(self.pack(entries=entries), self.profile_path, release_scope_root=source)

    def test_release_scope_checks_complete_pack_for_all_excluded_forms(self):
        source, scope, excluded = self.write_scope_fixture()
        scene = next(row["path"] for row in scope["exclusions"] if row["path"].endswith(".tscn"))
        imported = ".godot/imported/" + Path(excluded["path"]).name + "-" + "a" * 32 + ".s3tc.ctex"
        exported = ".godot/exported/1337/export-" + "b" * 32 + "-" + Path(scene).stem + ".scn"
        leaks = [excluded["path"], excluded["path"] + ".import", excluded["path"] + ".remap",
                 imported, scene, exported, excluded["imported_path"], "res://" + excluded["imported_path"]]
        for leak in leaks:
            with self.subTest(leak=leak), self.assertRaisesRegex(ValueError, "Excluded .*present"):
                profile_tool.verify_pack(self.pack(entries={".godot/imported/example.ctex": self.payload, leak: b"leak"}),
                                         self.profile_path, release_scope_root=source)

    def test_release_scope_rejects_tampered_guard(self):
        source, scope, _ = self.write_scope_fixture()
        (source / scope["guarded_sources"][0]["path"]).write_text("changed guard")
        with self.assertRaisesRegex(ValueError, "dependency guard changed"):
            profile_tool.verify_pack(self.pack(), self.profile_path, release_scope_root=source)

    def test_release_scope_still_checks_active_directory_digest(self):
        source, _, _ = self.write_scope_fixture()
        pack = self.pack()
        data = bytearray(pack.read_bytes())
        # Corrupt directory MD5 only: active payload SHA still matches profile.
        data[-20] ^= 1
        pack.write_bytes(data)
        with self.assertRaisesRegex(ValueError, "differs from admitted import"):
            profile_tool.verify_pack(pack, self.profile_path, release_scope_root=source)

    def test_release_scope_rejects_missing_scope_and_stale_excluded_media(self):
        source, scope, _ = self.write_scope_fixture()
        with self.assertRaisesRegex(ValueError, "Invalid or missing release art scope"):
            profile_tool.verify_pack(self.pack(), self.profile_path, release_scope_root=self.root / "other-source")
        (source / scope["exclusions"][0]["path"]).write_text("unreviewed media")
        with self.assertRaisesRegex(ValueError, "hash/path mismatch"):
            profile_tool.verify_pack(self.pack(), self.profile_path, release_scope_root=source)

    def test_release_scope_rejects_unknown_exclusion(self):
        source, scope, _ = self.write_scope_fixture()
        scope["exclusions"].append({"id": "unreviewed", "path": self.path})
        (source / "data/art/release_scope.json").write_text(json.dumps(scope))
        with self.assertRaisesRegex(ValueError, "exactly"):
            profile_tool.verify_pack(self.pack(), self.profile_path, release_scope_root=source)

    def test_release_scope_still_requires_nonempty_pack_and_size_budget(self):
        source, _, _ = self.write_scope_fixture()
        with self.assertRaisesRegex(ValueError, "Actual nonempty release package"):
            profile_tool.verify_pack(self.pack(entries={}), self.profile_path, release_scope_root=source)
        self.profile["max_pack_bytes"] = 1
        self.save_profile()
        with self.assertRaisesRegex(ValueError, "exceeds audited budget"):
            profile_tool.verify_pack(self.pack(), self.profile_path, release_scope_root=source)


if __name__ == "__main__":
    unittest.main()
