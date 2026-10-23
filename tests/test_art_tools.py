#!/usr/bin/env python3
"""Standard-library tests for authored-art manifests and CLI failure modes."""

from __future__ import annotations

import importlib.util
import copy
import hashlib
import json
import re
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def load_tool(name: str):
	path = ROOT / f"tools/art/{name}.py"
	spec = importlib.util.spec_from_file_location(name, path)
	if spec is None or spec.loader is None:
		raise RuntimeError(f"cannot import {path}")
	module = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(module)
	return module


class ArtToolTests(unittest.TestCase):
	@classmethod
	def setUpClass(cls) -> None:
		cls.validator_module = load_tool("validate_art")
		cls.merger_module = load_tool("merge_art_fragments")
		cls.scope_module = load_tool("release_scope")

	def _scope_fixture(self, root: Path) -> dict:
		document = json.loads((ROOT / "data/art/release_scope.json").read_text())
		for family in {**self.scope_module.FAMILIES, **self.scope_module.UI_EXCLUDED_IDS}:
			fragment = json.loads((ROOT / f"data/art/fragments/{family}.json").read_text())
			for asset in fragment["runtime_assets"]:
				if not any(row["id"] == asset["id"] for row in document["exclusions"]):
					continue
				path = root / asset["path"].removeprefix("res://")
				path.parent.mkdir(parents=True, exist_ok=True)
				path.write_bytes((asset["id"] + " synthetic fixture").encode())
				asset["sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
				next(row for row in document["exclusions"] if row["id"] == asset["id"])["sha256"] = asset["sha256"]
			path = root / f"data/art/fragments/{family}.json"
			path.parent.mkdir(parents=True, exist_ok=True)
			path.write_text(json.dumps(fragment))
		for guard in document["guarded_sources"]:
			path = root / guard["path"]
			path.parent.mkdir(parents=True, exist_ok=True)
			path.write_bytes((ROOT / guard["path"]).read_bytes())
		(root / self.scope_module.SCOPE_PATH).write_text(json.dumps(document))
		return document

	def test_release_scope_exact_127_false_assets_and_guard_pins(self) -> None:
		paths = self.scope_module.release_exclusion_paths(ROOT)
		self.assertEqual(len(paths), 127)
		self.assertEqual(paths, tuple(sorted(set(paths))))
		self.assertEqual(self.scope_module.validate_dependencies(ROOT), [])
		with tempfile.TemporaryDirectory(prefix="waddle-art-scope-") as directory:
			root = Path(directory)
			original = self._scope_fixture(root)
			self.assertEqual(len(self.scope_module.release_exclusion_paths(root)), 127)
			for mutation in ("missing", "foreign", "wildcard", "stale_hash", "missing_guard", "guard_hash"):
				with self.subTest(mutation=mutation):
					document = copy.deepcopy(original)
					if mutation == "missing": document["exclusions"].pop()
					elif mutation == "foreign": document["exclusions"].append(dict(document["exclusions"][0], id="foreign"))
					elif mutation == "wildcard": document["exclusions"][0]["path"] = "assets/art/*"
					elif mutation == "stale_hash": document["exclusions"][0]["sha256"] = "0" * 64
					elif mutation == "missing_guard": document["guarded_sources"].pop()
					else: document["guarded_sources"][0]["sha256"] = "0" * 64
					(root / self.scope_module.SCOPE_PATH).write_text(json.dumps(document))
					with self.assertRaises(ValueError): self.scope_module.load_scope(root)
			(root / self.scope_module.SCOPE_PATH).write_text(json.dumps(original))
			(root / original["exclusions"][0]["path"]).write_bytes(b"changed preserved WIP")
			with self.assertRaisesRegex(ValueError, "hash/path mismatch"):
				self.scope_module.load_scope(root)

	def test_release_scope_cannot_exclude_promoted_or_changed_family(self) -> None:
		with tempfile.TemporaryDirectory(prefix="waddle-art-scope-") as directory:
			root = Path(directory)
			self._scope_fixture(root)
			path = root / "data/art/fragments/hero_penguin_v1.json"
			original = json.loads(path.read_text())
			for mutation in ("approved", "extra"):
				with self.subTest(mutation=mutation):
					document = copy.deepcopy(original)
					if mutation == "approved": document["runtime_assets"][0]["production_ready"] = True
					else: document["runtime_assets"].append(dict(document["runtime_assets"][0], id="foreign"))
					path.write_text(json.dumps(document))
					with self.assertRaises(ValueError): self.scope_module.load_scope(root)

	def test_release_scope_rejects_enabled_race_even_with_updated_guard_hash(self) -> None:
		with tempfile.TemporaryDirectory(prefix="waddle-art-race-scope-") as directory:
			root = Path(directory)
			document = self._scope_fixture(root)
			path = root / "scripts/utilities/game_config.gd"
			path.write_text(path.read_text().replace("const RACE_VISIBLE_IN_MVP: bool = false",
				"const RACE_VISIBLE_IN_MVP: bool = true"))
			guard = next(row for row in document["guarded_sources"] if row["path"] == "scripts/utilities/game_config.gd")
			guard["sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
			(root / self.scope_module.SCOPE_PATH).write_text(json.dumps(document))
			with self.assertRaisesRegex(ValueError, "RACE_VISIBLE_IN_MVP=false"):
				self.scope_module.load_scope(root)

	def test_release_scope_rejects_incomplete_ui_guard_even_with_updated_pin(self) -> None:
		with tempfile.TemporaryDirectory(prefix="waddle-art-ui-scope-") as directory:
			root = Path(directory)
			document = self._scope_fixture(root)
			path = root / "scripts/ui/expedition_menu_style.gd"
			original = path.read_text()
			ui = next(row for row in document["exclusions"] if row["family"] in self.scope_module.UI_EXCLUDED_IDS)
			for replacement in ("", '\t"res://assets/art/unreviewed.png",\n'):
				with self.subTest(replacement=replacement):
					path.write_text(original.replace('\t"res://' + ui["path"] + '",\n', replacement, 1))
					guard = next(row for row in document["guarded_sources"] if row["path"] == "scripts/ui/expedition_menu_style.gd")
					guard["sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
					(root / self.scope_module.SCOPE_PATH).write_text(json.dumps(document))
					with self.assertRaisesRegex(ValueError, "exact 41 scoped paths"):
						self.scope_module.load_scope(root)

	def test_release_scope_dependency_leaks_and_eager_imports_fail(self) -> None:
		with tempfile.TemporaryDirectory(prefix="waddle-art-scope-") as directory:
			root = Path(directory)
			document = self._scope_fixture(root)
			target = document["exclusions"][0]["path"]
			for suffix, content in (("gd", 'var resource = load("res://%s")'),
					("tscn", '[ext_resource path="res://%s" type="PackedScene" id="1"]'),
					("tres", '[ext_resource path="res://%s" type="Texture2D" id="1"]')):
				with self.subTest(suffix=suffix):
					path = root / f"scripts/unreviewed.{suffix}"
					path.write_text(content % target)
					self.assertTrue(any("dependency leak" in item for item in self.scope_module.validate_dependencies(root)))
					path.unlink()
			guard = next(row for row in document["guarded_sources"] if row["allowed_resources"])
			path = root / guard["path"]
			path.write_text(path.read_text() + '\nconst BAD = preload("res://' + guard["allowed_resources"][0] + '")\n')
			with self.assertRaisesRegex(ValueError, "dependency guard changed"):
				self.scope_module.validate_dependencies(root)
			# Even changing the recorded guard pin cannot authorize an eager edge.
			guard["sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
			(root / self.scope_module.SCOPE_PATH).write_text(json.dumps(document))
			self.assertTrue(any("Eager excluded" in item for item in self.scope_module.validate_dependencies(root)))

	def test_release_presets_require_every_exact_exclusion(self) -> None:
		paths = self.scope_module.release_exclusion_paths(ROOT)
		def preset(values): return '[preset.0]\nexclude_filter=' + json.dumps(','.join(values)) + '\n'
		self.assertEqual(self.scope_module.validate_preset_exclusions(preset(paths), paths, "fixture"), [])
		for missing in (paths[:-1], ["assets/art/*"], []):
			with self.subTest(missing=missing):
				self.assertTrue(self.scope_module.validate_preset_exclusions(preset(missing), paths, "fixture"))
		self.assertTrue(self.scope_module.validate_preset_exclusions("", paths, "fixture"))
		self.assertTrue(self.scope_module.validate_preset_exclusions(
			preset(paths) + '[preset.1]\nexclude_filter="tests/*"\n', paths, "fixture"))
		self.assertTrue(self.scope_module.validate_preset_exclusions(preset(paths) + preset(paths), paths, "fixture"))
		self.assertTrue(self.scope_module.validate_preset_exclusions(
			preset(paths) + 'exclude_filter="tests/*"\n', paths, "fixture"))
		self.assertEqual(self.scope_module.validate_preset_exclusions(
			preset(paths) + '[preset.0.options]\nhtml/head_include="<script>\n[preset.99]\n</script>"\n', paths, "fixture"), [])
		self.assertTrue(self.scope_module.validate_preset_exclusions(
			preset(paths) + '[preset.0.options]\nhtml/head_include="unclosed\n', paths, "fixture"))

	def test_release_package_rejects_original_remap_and_platform_import_leaks(self) -> None:
		module = self.scope_module
		with tempfile.TemporaryDirectory(prefix="waddle-art-pack-membership-") as directory:
			root = Path(directory)
			self._scope_fixture(root)
			paths = module.release_exclusion_paths(root)
			self.assertTrue(module.verify_release_package_entries(root, ["project.binary"])["pass"])
			with self.assertRaises(ValueError): module.verify_release_package_entries(root, [])
			for path in paths:
				for name in (path, path + ".import", path + ".remap",
						"assetPackInstallTime/assets/" + path,
						".godot/imported/" + Path(path).name + "-" + "a" * 32 + ".astc.ctex",
						"assetPackInstallTime/assets/.godot/imported/" + Path(path).name + "-" + "b" * 32 + ".scn",
						".godot/exported/133200997/export-" + "c" * 32 + "-" + Path(path).stem + ".scn",
						"assetPackInstallTime/assets/.godot/exported/133200997/export-" + "d" * 32 + "-" + Path(path).stem + ".res"):
					with self.subTest(name=name):
						with self.assertRaisesRegex(ValueError, "present in release package"):
							module.verify_release_package_entries(root, ["project.binary", name])

	def test_release_package_reads_actual_pck_directory(self) -> None:
		with tempfile.TemporaryDirectory(prefix="waddle-art-pck-") as directory:
			pack = Path(directory) / "fixture.pck"
			def write_pack(name):
				payload = b"synthetic game resource"
				name_bytes = name.encode() + b"\0"
				directory = 40 + len(payload)
				pack.write_bytes(struct.pack("<6I2Q", 0x43504447, 4, 4, 7, 1, 2, 0, directory)
					+ payload + struct.pack("<II", 1, len(name_bytes)) + name_bytes
					+ struct.pack("<QQ", 40, len(payload)) + hashlib.md5(payload).digest() + struct.pack("<I", 0))
			write_pack("project.binary")
			self.assertTrue(self.scope_module.verify_release_pck(ROOT, pack)["pass"])
			write_pack(self.scope_module.release_exclusion_paths(ROOT)[0] + ".remap")
			with self.assertRaisesRegex(ValueError, "present in release package"):
				self.scope_module.verify_release_pck(ROOT, pack)

	def test_excluded_qa_keeps_hash_license_orphan_and_nonexcluded_readiness_gates(self) -> None:
		module = self.validator_module
		review = module.ArtValidator(include_review_fragments=True)
		self.assertTrue(review.validate(), review.errors)
		strict = module.ArtValidator()
		strict.review_asset_ids = review.review_asset_ids
		strict.release_excluded_ids = {entry["id"] for entry in self.scope_module.load_scope(ROOT)["exclusions"]}
		original = copy.deepcopy(review.runtime)
		for mutation, message in (("none", "must be production_ready=true before registration"),
				("hash", "sha256 does not match file"), ("license", "uses unknown license_id"),
				("orphan", "unregistered runtime art file"), ("readiness_type", "must be production_ready=true before registration")):
			with self.subTest(mutation=mutation):
				strict.runtime = copy.deepcopy(original)
				strict.errors.clear()
				entry = next(row for row in strict.runtime["assets"] if row["id"] in strict.release_excluded_ids)
				if mutation == "none":
					# Keep this negative case meaningful after legitimate future
					# promotions close the current nonexcluded readiness backlog.
					next(row for row in strict.runtime["assets"] if row.get("production_ready") is True
						and row["id"] not in strict.release_excluded_ids)["production_ready"] = False
				elif mutation == "hash": entry["sha256"] = "0" * 64
				elif mutation == "license": entry["license_id"] = "unknown"
				elif mutation == "orphan": strict.runtime["assets"].remove(entry)
				elif mutation == "readiness_type": entry["production_ready"] = "false"
				strict._validate_runtime()
				self.assertTrue(any(message in error for error in strict.errors), strict.errors)
				if mutation == "none":
					self.assertEqual(len(strict.errors), review.unresolved_review_count - 127 + 1)

	def test_repository_authoring_inventory_validates(self) -> None:
		validator = self.validator_module.ArtValidator(include_review_fragments=True)
		self.assertTrue(validator.validate(), "\n".join(validator.errors))
		expected = sum(entry.get("production_ready") is False
			for entry in validator.runtime["assets"] if entry["id"] in validator.review_asset_ids)
		self.assertEqual(validator.unresolved_review_count, expected)

	def test_review_integrity_never_promotes_central_unapproved_asset(self) -> None:
		validator = self.validator_module.ArtValidator(include_review_fragments=True)
		original_load = validator.load_json
		def load_with_unapproved_central(path, label):
			data = original_load(path, label)
			if path == self.validator_module.RUNTIME_MANIFEST:
				data["assets"][0]["production_ready"] = False
			return data
		with patch.object(validator, "load_json", side_effect=load_with_unapproved_central):
			self.assertFalse(validator.validate())
		self.assertTrue(any("must be production_ready=true before registration" in error
			for error in validator.errors), validator.errors)

	def test_screen_space_sampling_policy_is_explicit_and_ui_only(self) -> None:
		module = self.validator_module
		with tempfile.TemporaryDirectory(prefix="waddle-art-sampling-") as directory:
			root = Path(directory).resolve()
			image = root / "assets/art/ui/menu/fish.png"
			image.parent.mkdir(parents=True)
			image.write_bytes((ROOT / "assets/art/ui/menu/home_fish_symbol_clean_v2.png").read_bytes())
			(root / "NOTICE.md").write_text("Project-original test fixture.")
			entry = {"id": "test_ui_fish", "kind": "texture", "groups": ["frontend"],
				"path": "res://assets/art/ui/menu/fish.png", "sha256": module.file_sha256(image),
				"license_id": "project_original", "production_ready": True,
				"source_export_id": "test_source", "sampling_policy": "screen_space_no_mipmaps"}
			validator = module.ArtValidator()
			validator.runtime = json.loads(module.RUNTIME_MANIFEST.read_text())
			validator.runtime["licenses"] = [{"id": "project_original", "notice_path": "res://NOTICE.md"}]
			def check(candidate, mipmaps, compression=0):
				validator.runtime["assets"] = [candidate]
				image.with_name(image.name + ".import").write_text(
					f"compress/mode={compression}\nmipmaps/generate={mipmaps}\n")
				validator.errors.clear()
				validator._validate_runtime()
				return list(validator.errors)
			with patch.object(module, "ROOT", root):
				self.assertEqual(check(entry, "false"), [])
				self.assertTrue(any("requires mipmaps/generate=false" in error
					for error in check(entry, "true")))
				default = {key: value for key, value in entry.items() if key != "sampling_policy"}
				self.assertTrue(any("must generate mipmaps" in error for error in check(default, "false")))
				self.assertEqual(check(default, "true"), [])
				self.assertTrue(any("must generate mipmaps" in error for error in check(default, "missing")))
				self.assertTrue(any("VRAM compressed" in error for error in check(entry, "false", 2)))
				for changes, message in (({"sampling_policy": "unknown"}, "unknown sampling_policy"),
						({"sampling_policy": None}, "unknown sampling_policy"),
						({"kind": "material"}, "restricted to frontend UI textures"),
						({"groups": ["runner"]}, "restricted to frontend UI textures"),
						({"path": "res://assets/art/runner/fish.png"}, "restricted to frontend UI textures"),
						({"path": "res://assets/art/ui/../runner/fish.png"}, "restricted to frontend UI textures")):
					with self.subTest(changes=changes):
						self.assertTrue(any(message in error for error in check(dict(entry, **changes), "false")))

	def test_strict_release_rejects_review_only_registration(self) -> None:
		review = self.validator_module.ArtValidator(include_review_fragments=True)
		self.assertTrue(review.validate(), "\n".join(review.errors))
		strict = self.validator_module.ArtValidator()
		strict.runtime = copy.deepcopy(review.runtime)
		# A rejected proof remains forbidden even if someone copies its record
		# into a production catalog. Strict validation has no review exemptions.
		strict.runtime["assets"][0]["production_ready"] = False
		strict._validate_runtime()
		self.assertTrue(any("must be production_ready=true before registration" in error
			for error in strict.errors), strict.errors)

	def test_review_inventory_still_rejects_orphans_hashes_and_licenses(self) -> None:
		validator = self.validator_module.ArtValidator(include_review_fragments=True)
		self.assertTrue(validator.validate(), "\n".join(validator.errors))
		original = copy.deepcopy(validator.runtime)
		for mutation, expected_error in (("orphan", "unregistered runtime art file"),
				("hash", "sha256 does not match file"), ("license", "uses unknown license_id"),
				("readiness_type", "must be production_ready=true before registration")):
			with self.subTest(mutation=mutation):
				validator.runtime = copy.deepcopy(original)
				validator.errors.clear()
				entry = next(asset for asset in validator.runtime["assets"]
					if asset["id"] in validator.review_asset_ids)
				if mutation == "orphan":
					validator.runtime["assets"].remove(entry)
				elif mutation == "hash":
					entry["sha256"] = "0" * 64
				elif mutation == "license":
					entry["license_id"] = "unapproved_test_license"
				else:
					entry["production_ready"] = "false"
				validator._validate_runtime()
				self.assertTrue(any(expected_error in error for error in validator.errors), validator.errors)

	def test_unverified_reference_is_source_only(self) -> None:
		validator = self.validator_module.ArtValidator(include_review_fragments=True)
		self.assertTrue(validator.validate(), "\n".join(validator.errors))
		self.assertEqual(
			next(item for item in validator.source["concepts"]
				if item["id"] == "hero_penguin_user_reference_2026_08_18")["license_id"],
			"reference_unverified",
		)
		validator.runtime["assets"][0]["license_id"] = "reference_unverified"
		validator.errors.clear()
		validator._validate_runtime()
		self.assertTrue(any("cannot use source-only reference license" in error
			for error in validator.errors), validator.errors)
		validator.source["exports"][0]["license_id"] = "reference_unverified"
		validator.errors.clear()
		validator._validate_source()
		self.assertTrue(any("cannot use source-only reference license" in error
			for error in validator.errors), validator.errors)

	def test_lod_contract_does_not_relax_character_budget(self) -> None:
		validator = self.validator_module.ArtValidator(include_review_fragments=True)
		self.assertTrue(validator.validate(), "\n".join(validator.errors))
		lod = next(job for job in validator.source["exports"] if job["id"] == "hero_penguin_v1_lod1")
		self.assertEqual(lod["asset_class"], "character_lod")
		lod["expected"]["lod0_triangles_max"] = 13000
		validator._validate_source()
		self.assertTrue(any("lod0_triangles_max must be 12000 for character_lod" in error
			for error in validator.errors), validator.errors)
		self.assertEqual(self.validator_module.ASSET_CLASS_BUDGETS["character"]["lod0_triangles_max"], 25000)

	def test_exporter_and_validator_share_asset_class_vocabulary(self) -> None:
		exporter = load_tool("export_art")
		self.assertEqual(exporter.ASSET_CLASSES, set(self.validator_module.ASSET_CLASS_BUDGETS))

	def test_concept_dimensions_and_hash(self) -> None:
		path = ROOT / "art_src/runner/style/concepts/runner_day_keyart_v1.png"
		self.assertEqual(self.validator_module.png_dimensions(path), (1024, 1536))
		self.assertEqual(
			self.validator_module.file_sha256(path),
			"4567688130ca91620948904f0e5aefd0100dc5e9f938d2dd6357127d91ffcad6",
		)

	def test_concept_schema_accepts_scoped_art_source_paths(self) -> None:
		schema = json.loads(
			(ROOT / "art_src/runner/source_manifest.schema.json").read_text(encoding="utf-8")
		)
		concept = schema["properties"]["concepts"]["items"]["properties"]
		for key in ("path", "prompt_path"):
			pattern = re.compile(concept[key]["pattern"])
			self.assertIsNotNone(pattern.match("art_src/characters/hero_reference.png"))
			self.assertIsNotNone(pattern.match("art_src/runner/day/trim_reference.png"))
			self.assertIsNone(pattern.match("assets/art/runtime.png"))
			self.assertIsNone(pattern.match("../art_src/escaped.png"))

	def test_generated_schema_accepts_only_ui_painted_and_fish_sources(self) -> None:
		schema = json.loads(
			(ROOT / "art_src/runner/source_manifest.schema.json").read_text(encoding="utf-8")
		)
		generated = schema["properties"]["generated_assets"]["items"]["properties"]
		for key in ("path", "prompt_path"):
			pattern = re.compile(generated[key]["pattern"])
			for value in ("art_src/ui/runner/icons.png", "art_src/runner/painted/ice.png",
					"art_src/runner/fish/collectible.png"):
				self.assertIsNotNone(pattern.match(value), value)
			for value in ("art_src/runner/day/ice.png", "art_src/runner/painted_other/ice.png",
					"art_src/runner/fish_other/ice.png", "art_src/runner/fishing/ice.png",
					"art_src/characters/ice.png", "assets/art/ice.png", "../art_src/ui/ice.png"):
				self.assertIsNone(pattern.match(value), value)

	def test_painted_runner_sources_keep_path_hash_license_and_orphan_checks(self) -> None:
		module = self.validator_module
		with tempfile.TemporaryDirectory(prefix="waddle-art-source-") as directory:
			root = Path(directory)
			painted = root / "art_src/runner/painted"
			painted.mkdir(parents=True)
			image = painted / "ice.png"
			image.write_bytes((ROOT / "art_src/runner/painted/runner_painted_ice_v1.png").read_bytes())
			prompt = painted / "ice.prompt.md"
			prompt.write_text("Test generated material source.", encoding="utf-8")
			entry = {
				"id": "test_painted_ice", "path": "art_src/runner/painted/ice.png",
				"prompt_path": "art_src/runner/painted/ice.prompt.md",
				"sha256": module.file_sha256(image), "dimensions": list(module.png_dimensions(image)),
				"generated_on": "2026-10-07", "generator": "test fixture",
				"license_id": "project_original", "status": "production_source",
			}
			validator = module.ArtValidator()
			validator.runtime = {"licenses": [{"id": "project_original"}]}
			validator.source = {"schema_version": module.SCHEMA_VERSION,
				"blender_version": module.BLENDER_VERSION, "exports": [], "concepts": [],
				"generated_assets": [entry]}
			with patch.object(module, "ROOT", root):
				validator._validate_source()
				self.assertEqual(validator.errors, [])
				mutations = (
					("path", "art_src/runner/painted/../ice.png", "must stay below"),
					("prompt_path", "art_src/runner/painted/../ice.prompt.md", "must stay below"),
					("sha256", "0" * 64, "sha256 is invalid or stale"),
					("license_id", "unapproved_test_license", "uses unknown license_id"),
				)
				for key, value, error in mutations:
					with self.subTest(mutation=key):
						validator.source["generated_assets"] = [dict(entry, **{key: value})]
						validator.errors.clear()
						validator._validate_source()
						self.assertTrue(any(error in item for item in validator.errors), validator.errors)
				validator.source["generated_assets"] = [entry]
				(painted / "unregistered.png").write_bytes(image.read_bytes())
				validator.errors.clear()
				validator._validate_source()
				self.assertIn("unregistered generated source: art_src/runner/painted/unregistered.png",
					validator.errors)

	def test_fish_source_keeps_provenance_orphan_and_runtime_source_guards(self) -> None:
		module = self.validator_module
		with tempfile.TemporaryDirectory(prefix="waddle-fish-source-") as directory:
			root = Path(directory)
			folder = root / "art_src/runner/fish"
			folder.mkdir(parents=True)
			image = folder / "fish.png"
			image.write_bytes((ROOT / "assets/art/runner/collectible_fish_v1.png").read_bytes())
			prompt = folder / "fish.prompt.md"
			prompt.write_text("Fixture generation brief, not a real asset approval.")
			entry = {"id": "test_fish", "path": "art_src/runner/fish/fish.png",
				"prompt_path": "art_src/runner/fish/fish.prompt.md",
				"sha256": module.file_sha256(image), "dimensions": list(module.png_dimensions(image)),
				"generated_on": "2026-10-20", "generator": "test fixture",
				"license_id": "project_original", "status": "production_source"}
			validator = module.ArtValidator()
			validator.runtime = {"licenses": [{"id": "project_original"}],
				"assets": [{"id": "test_runtime_fish", "source_export_id": "test_fish"}]}
			validator.source = {"schema_version": module.SCHEMA_VERSION,
				"blender_version": module.BLENDER_VERSION, "exports": [], "concepts": [],
				"generated_assets": [entry]}
			with patch.object(module, "ROOT", root):
				validator._validate_source()
				validator._validate_cross_manifest()
				self.assertEqual(validator.errors, [])
				for key, value, expected in (
					("path", "art_src/runner/fish/../fish_other/fish.png", "must stay below"),
					("prompt_path", "art_src/runner/fish/../fish_other/fish.prompt.md", "must stay below"),
					("sha256", "0" * 64, "sha256 is invalid or stale"),
					("dimensions", [1, 1], "dimensions do not match PNG"),
					("license_id", "unknown_license", "uses unknown license_id"),
					("status", "art_direction_only", "must be production_source")):
					with self.subTest(mutation=key):
						validator.source["generated_assets"] = [dict(entry, **{key: value})]
						validator.errors.clear()
						validator._validate_source()
						self.assertTrue(any(expected in error for error in validator.errors), validator.errors)
				validator.source["generated_assets"] = [entry]
				prompt.unlink()
				validator.errors.clear()
				validator._validate_source()
				self.assertIn("generated asset test_fish prompt provenance is missing", validator.errors)
				prompt.write_text("Fixture generation brief.")
				validator.source["generated_assets"] = []
				validator.errors.clear()
				validator._validate_source()
				validator._validate_cross_manifest()
				self.assertIn("unregistered generated source: art_src/runner/fish/fish.png", validator.errors)
				self.assertIn("runtime asset test_runtime_fish references unknown source test_fish", validator.errors)

	def test_ui_direction_concepts_remain_registered_without_runtime_promotion(self) -> None:
		module = self.validator_module
		with tempfile.TemporaryDirectory(prefix="waddle-ui-concept-") as directory:
			root = Path(directory)
			folder = root / "art_src/ui/concepts"
			folder.mkdir(parents=True)
			image = folder / "outfit.png"
			image.write_bytes((ROOT / "art_src/ui/wardrobe_concepts/emperor_winter_v1.png").read_bytes())
			(folder / "outfit.prompt.md").write_text("Unapproved outfit direction.")
			entry = {"id": "test_outfit", "path": "art_src/ui/concepts/outfit.png",
				"prompt_path": "art_src/ui/concepts/outfit.prompt.md",
				"sha256": module.file_sha256(image), "dimensions": list(module.png_dimensions(image)),
				"generated_on": "2026-10-07", "generator": "test fixture",
				"license_id": "project_original", "status": "art_direction_only"}
			validator = module.ArtValidator()
			validator.runtime = {"licenses": [{"id": "project_original"}]}
			validator.source = {"schema_version": module.SCHEMA_VERSION,
				"blender_version": module.BLENDER_VERSION, "exports": [],
				"concepts": [entry], "generated_assets": []}
			with patch.object(module, "ROOT", root):
				validator._validate_source()
				self.assertEqual(validator.errors, [])
				entry["status"] = "production_source"
				validator._validate_source()
				self.assertIn("concept test_outfit must remain art_direction_only", validator.errors)
				entry["status"] = "art_direction_only"
				entry["sha256"] = "0" * 64
				validator.errors.clear()
				validator._validate_source()
				self.assertIn("concept test_outfit sha256 is invalid or stale", validator.errors)
				entry["sha256"] = module.file_sha256(image)
				(folder / "unregistered.png").write_bytes(image.read_bytes())
				validator.errors.clear()
				validator._validate_source()
				self.assertIn("unregistered generated source: art_src/ui/concepts/unregistered.png", validator.errors)

	def test_missing_blender_is_actionable(self) -> None:
		result = subprocess.run(
			[
				sys.executable,
				str(ROOT / "tools/art/export_art.py"),
				"--check-blender",
				"--blender",
				str(ROOT / "tests/fixtures/art/definitely_missing_blender"),
			],
			cwd=ROOT,
			capture_output=True,
			text=True,
			check=False,
		)
		self.assertEqual(result.returncode, 2)
		self.assertIn("Blender 5.2.0 LTS not found", result.stderr)
		self.assertIn("BLENDER_BIN", result.stderr)

	def test_export_dry_run_needs_no_blender(self) -> None:
		result = subprocess.run(
			[sys.executable, str(ROOT / "tools/art/export_art.py"), "--dry-run"],
			cwd=ROOT,
			capture_output=True,
			text=True,
			check=False,
		)
		self.assertEqual(result.returncode, 0, result.stderr)
		self.assertTrue(
			"no authored Blender export jobs registered" in result.stdout
			or "[art-export] JOB " in result.stdout,
			result.stdout,
		)

	def test_fragment_merge_is_idempotent(self) -> None:
		runtime = {"assets": []}
		source = {"exports": [], "generated_assets": [], "concepts": []}
		fragment = {
			"runtime_assets": [{"id": "sample", "path": "res://assets/art/sample.glb"}],
			"source_exports": [{"id": "sample_source", "output": "assets/art/sample.glb"}],
			"generated_assets": [],
			"concepts": [],
		}
		merged_runtime, merged_source, counts = self.merger_module.merge_documents(
			runtime, source, [fragment, fragment]
		)
		self.assertEqual([entry["id"] for entry in merged_runtime["assets"]], ["sample"])
		self.assertEqual([entry["id"] for entry in merged_source["exports"]], ["sample_source"])
		self.assertEqual(counts["runtime_assets"], 1)

	def test_fragment_merge_rejects_conflict(self) -> None:
		runtime = {"assets": [{"id": "sample", "path": "res://assets/art/a.glb"}]}
		source = {"exports": [], "generated_assets": [], "concepts": []}
		fragment = {
			"runtime_assets": [{"id": "sample", "path": "res://assets/art/b.glb"}],
			"source_exports": [],
			"generated_assets": [],
			"concepts": [],
		}
		with self.assertRaisesRegex(ValueError, "conflicting runtime_assets ID sample"):
			self.merger_module.merge_documents(runtime, source, [fragment])

	def test_release_projection_preserves_unapproved_nonexcluded_and_full_fragment(self) -> None:
		excluded = {"id": "qa", "path": "assets/art/qa.tscn", "sha256": "a" * 64}
		qa = {"id": "qa", "path": "res://assets/art/qa.tscn", "sha256": "a" * 64, "production_ready": False}
		runtime = {"assets": [dict(qa), {"id": "still_pending", "production_ready": False}]}
		result = self.merger_module.release_runtime_projection(runtime, [excluded], set())
		self.assertEqual(result["assets"], [{"id": "still_pending", "production_ready": False}])
		self.assertEqual(len(runtime["assets"]), 2)
		with self.assertRaises(ValueError):
			self.merger_module.release_runtime_projection(runtime, [excluded], {"qa"})
		with self.assertRaises(ValueError):
			self.merger_module.release_runtime_projection({"assets": []}, [excluded], set())
		for key, value in (("production_ready", True), ("sha256", "0" * 64), ("path", "res://assets/art/foreign.tscn")):
			with self.subTest(mutation=key):
				with self.assertRaises(ValueError):
					self.merger_module.release_runtime_projection({"assets": [dict(qa, **{key: value})]}, [excluded], set())

	def test_khronos_validator_is_exactly_pinned(self) -> None:
		package = json.loads((ROOT / "tools/art/package.json").read_text(encoding="utf-8"))
		lock = json.loads((ROOT / "tools/art/package-lock.json").read_text(encoding="utf-8"))
		self.assertEqual(package["dependencies"]["gltf-validator"], "2.0.0-dev.3.10")
		self.assertEqual(
			lock["packages"]["node_modules/gltf-validator"]["version"],
			"2.0.0-dev.3.10",
		)


if __name__ == "__main__":
	unittest.main()
