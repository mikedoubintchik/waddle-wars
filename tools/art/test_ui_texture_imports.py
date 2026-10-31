#!/usr/bin/env python3
"""Pixel metric and source-preservation contract tests; no engine required."""
import importlib.util
import hashlib
import json
import shutil
import struct
from pathlib import Path
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location("ui_texture_imports", Path(__file__).with_name("ui_texture_imports.py"))
tool = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(tool)


class QualityTests(unittest.TestCase):
    def test_quality_change_preserves_every_other_setting(self):
        text = "compress/mode=0\ncompress/lossy_quality=0.7\nmipmaps/generate=false\nprocess/size_limit=0\nuid=original\n"
        after = tool.set_quality(text, 0.98)
        self.assertEqual(tool.non_quality_settings(text), tool.non_quality_settings(after))
        self.assertIn("compress/mode=1", after)
        for quality in [0.89, 1.1]:
            with self.assertRaises(ValueError):
                tool.set_quality(text, quality)

    def test_only_audited_webp_scopes(self):
        self.assertTrue(tool.allowed("assets/art/ui/menu/nested/a.webp"))
        self.assertTrue(tool.allowed("assets/art/ui/wardrobe_outfits_v1/a.webp"))
        for path in ["assets/art/ui/menu/a.png", "assets/art/ui/menu/../a.webp", "/assets/art/ui/menu/a.webp", "assets/art/runner/a.webp"]:
            self.assertFalse(tool.allowed(path))

    def test_payload12_scope_is_exact(self):
        self.assertEqual(len(tool.PAYLOAD12_PATHS), 2)
        for path in tool.PAYLOAD12_PATHS:
            self.assertTrue(tool.allowed(path))
        for path in ["assets/art/ui/course_posters/new.png",
                     "assets/art/ui/course_posters/aurora_ascent_wave1.png",
                     "assets/art/ui/course_posters/cinder_coast_wave2.png",
                     "assets/art/ui/course_posters/glacier_gauntlet_wave1.png",
                     "assets/art/ui/course_posters/iceberg_bay_wave2.png",
                     "assets/art/ui/course_posters/sapphire_hollow_wave2.png",
                     "assets/art/ui/course_posters/waddle_school_wave1.png",
                     "assets/art/ui/runner/inrun_v5/other.webp",
                     "assets/art/ui/course_posters/../course_posters/aurora_ascent_wave1.png"]:
            self.assertFalse(tool.allowed(path))

    def test_payload12_prepare_extracts_pack_baseline_and_merge_preserves_legacy(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / "source"
            root.mkdir()
            sources = ["assets/art/ui/menu/legacy.webp", *tool.PAYLOAD12_PATHS]
            entries, original = {}, {}
            for index, name in enumerate(sources):
                source = root / name
                source.parent.mkdir(parents=True, exist_ok=True)
                source.write_bytes(b"source differs from decoded baseline")
                imported = f".godot/imported/texture{index}.ctex"
                settings = (f'path="res://{imported}"\ncompress/mode=0\n'
                            'compress/lossy_quality=0.7\nmipmaps/generate=false\n')
                source.with_name(source.name + ".import").write_text(settings)
                entries[imported] = b"immutable packed CTEX " + str(index).encode()
                original[name] = (imported, settings)
            pack = Path(directory) / "baseline.pck"
            offset = 0
            payload = b"".join(entries.values())
            data = struct.pack("<6I2Q", 0x43504447, 4, 4, 7, 1, 2, 40, 40 + len(payload)) + payload
            data += struct.pack("<I", len(entries))
            for name, content in entries.items():
                encoded = name.encode()
                data += (struct.pack("<I", len(encoded)) + encoded + struct.pack("<QQ", offset, len(content))
                         + hashlib.md5(content).digest() + struct.pack("<I", 0))
                offset += len(content)
            pack.write_bytes(data)
            output = Path(directory) / "audit"
            receipt = tool.prepare(root, pack, output, 0.99, "payload12")
            self.assertEqual(receipt["count"], 2)
            rows = json.loads((output / "project/entries.json").read_text())
            for row in rows:
                baseline = output / "project" / row["baseline"].removeprefix("res://")
                self.assertEqual(baseline.read_bytes(), entries[row["imported"]])
                texture = output / "project" / row["imported"]
                texture.parent.mkdir(parents=True, exist_ok=True)
                texture.write_bytes(b"synthetic admitted CTEX")
                sidecar = output / "project" / (row["source"] + ".import")
                (output / "decoded").mkdir(exist_ok=True)
                for kind in ("baseline", "candidate"):
                    image = output / f"decoded/{row['id']}-{kind}.png"
                    image.write_bytes(b"synthetic decoded pixels")
                    row[f"decoded_{kind}_sha256"] = tool.sha(image)
                row.update(pass_=True)
                row["pass"] = row.pop("pass_")
                row.update(alpha_max_error=0, ssim_black=1.0, ssim_white=1.0,
                           visible_rgb_psnr_db=99.0, baseline_width=32, candidate_width=32,
                           baseline_height=32, candidate_height=32, baseline_mipmaps=False,
                           candidate_mipmaps=False, candidate_import_sha256=tool.sha(sidecar),
                           candidate_texture_sha256=tool.sha(texture), candidate_bytes=texture.stat().st_size)
            report = {"count": 2, "passed": 2, "rows": rows,
                      "thresholds": {"min_ssim": .995, "min_psnr_db": 35.0, "max_alpha_error": 0}}
            quality = output / "quality.json"
            quality.write_text(json.dumps(report))
            for name in ["tools/release/web_import_profile.py", "tools/release/web_pack_memory.py"]:
                target = root / name
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(tool.ROOT / name, target)
            name = sources[0]
            imported, settings = original[name]
            legacy = {"path": name, "source_sha256": tool.sha(root / name),
                      "sampler_settings_sha256": hashlib.sha256(tool.non_quality_settings(settings).encode()).hexdigest(),
                      "quality": .95, "mipmaps": False, "imported_path": imported,
                      "imported_sha256": hashlib.sha256(entries[imported]).hexdigest()}
            base = {"schema_version": 1, "helper_sha256": tool.LEGACY_HELPER_SHA256,
                    "pack_memory_helper_sha256": tool.sha(root / "tools/release/web_pack_memory.py"),
                    "quality_gate": report["thresholds"], "quality_receipt_sha256": "a" * 64,
                    "max_pack_bytes": 200000000, "assets": [legacy]}
            base_path = root / "base.json"
            base_path.write_text(json.dumps(base))
            pin = tool.sha(base_path)
            with self.assertRaisesRegex(ValueError, "hash-pinned"):
                tool.write_profile(root, output)
            with self.assertRaisesRegex(ValueError, "hash-pinned"):
                tool.write_profile(root, output, base_path, "0" * 64)
            result = tool.write_profile(root, output, base_path, pin)
            merged = json.loads(Path(result["profile"]).read_text())
            self.assertEqual(result["count"], 3)
            self.assertEqual(merged["max_pack_bytes"], 200000000)
            self.assertEqual(next(row for row in merged["assets"] if row["path"] == name), legacy)
            frozen = Path(result["profile"]).read_bytes()
            for field, value in [("alpha_max_error", 1), ("candidate_width", 16),
                                 ("candidate_mipmaps", True), ("decoded_baseline_sha256", "0" * 64),
                                 ("visible_rgb_psnr_db", float("nan")), ("candidate_texture_sha256", "0" * 64)]:
                old = rows[0][field]
                rows[0][field] = value
                quality.write_text(json.dumps(report))
                with self.assertRaises(ValueError):
                    tool.write_profile(root, output, base_path, pin)
                self.assertEqual(Path(result["profile"]).read_bytes(), frozen)
                rows[0][field] = old
            report["rows"] = rows[:-1]
            quality.write_text(json.dumps(report))
            with self.assertRaisesRegex(ValueError, "All prepared"):
                tool.write_profile(root, output, base_path, pin)

    def test_exact_pixels_score_one_and_alpha_error_is_not_hidden(self):
        from PIL import Image
        with tempfile.TemporaryDirectory() as directory:
            a, b = Path(directory) / "a.png", Path(directory) / "b.png"
            image = Image.new("RGBA", (32, 32), (70, 100, 130, 160))
            image.save(a)
            image.save(b)
            metrics = tool.pixel_metrics(a, b)
            self.assertEqual(metrics["alpha_max_error"], 0)
            self.assertAlmostEqual(metrics["ssim_black"], 1)
            self.assertAlmostEqual(metrics["ssim_white"], 1)
            image.putpixel((12, 12), (70, 100, 130, 159))
            image.save(b)
            self.assertEqual(tool.pixel_metrics(a, b)["alpha_max_error"], 1)

    def test_rgb_error_and_dimensions_are_checked(self):
        from PIL import Image
        with tempfile.TemporaryDirectory() as directory:
            a, b = Path(directory) / "a.png", Path(directory) / "b.png"
            Image.new("RGBA", (32, 32), (30, 50, 70, 255)).save(a)
            Image.new("RGBA", (32, 32), (100, 50, 70, 255)).save(b)
            metrics = tool.pixel_metrics(a, b)
            self.assertEqual(metrics["visible_rgb_max_error"], 70)
            self.assertLess(metrics["visible_rgb_psnr_db"], 35)
            Image.new("RGBA", (16, 16)).save(b)
            with self.assertRaisesRegex(ValueError, "dimensions"):
                tool.pixel_metrics(a, b)


if __name__ == "__main__":
    unittest.main()
