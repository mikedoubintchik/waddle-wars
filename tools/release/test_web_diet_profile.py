#!/usr/bin/env python3
"""Unit tests for the isolated Web asset diet and legacy-asset strip."""
import hashlib
import struct
import tempfile
import unittest
from pathlib import Path

import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
import web_diet_profile as diet


def _write_pck(path: Path, entries: dict[str, bytes]) -> None:
    """Write a minimal Godot 4.7.1 PCK (format v4, flags=2)."""
    buf = bytearray()
    dir_entries = []
    header_size = 40
    # Placeholder header; base=header_size
    data_chunks = bytearray()
    offset = 0
    for name, payload in entries.items():
        name_bytes = name.encode("utf-8") + b"\x00"
        pad = (-len(name_bytes)) % 4
        name_padded = name_bytes + b"\x00" * pad
        md5 = hashlib.md5(payload).digest()
        dir_entries.append((name_padded, offset, len(payload), md5))
        data_chunks.extend(payload)
        offset += len(payload)
    dir_offset = header_size + len(data_chunks)
    buf.extend(struct.pack("<6I2Q", 0x43504447, 4, 4, 7, 1, 2, header_size, dir_offset))
    buf.extend(data_chunks)
    buf.extend(struct.pack("<I", len(dir_entries)))
    for name_padded, off, size, md5 in dir_entries:
        buf.extend(struct.pack("<I", len(name_padded)))
        buf.extend(name_padded)
        buf.extend(struct.pack("<QQ", off, size))
        buf.extend(md5)
        buf.extend(struct.pack("<I", 0))
    path.write_bytes(buf)


class WebDietProfileTests(unittest.TestCase):
    def test_apply_web_diet_rewrites_isolated_copy_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            project = Path(tmp) / "project"
            project.mkdir()
            (project / "project.godot").write_text('[application]\nconfig/name="Waddle Wars"\n')
            (project / "export_presets.cfg").write_text(
                '[preset.0.options]\nvram_texture_compression/for_desktop=true\n'
                'vram_texture_compression/for_mobile=true\n'
            )

            def add_tex(rel: str, extra: str = ""):
                fp = project / rel
                fp.parent.mkdir(parents=True, exist_ok=True)
                fp.write_bytes(b"img")
                sidecar = fp.with_name(fp.name + ".import")
                sidecar.write_text(
                    '[remap]\nimporter="texture"\n[params]\n'
                    'compress/mode=0\ncompress/lossy_quality=0.95\n'
                    'detect_3d/compress_to=1\nprocess/size_limit=0\n' + extra
                )
                return fp, sidecar

            legacy, legacy_imp = add_tex("assets/art/ui/loader_penguin_expedition_v1.png")
            fb, fb_imp = add_tex("assets/art/ui/menu/feedback_penguin_v1.png")
            _, runner_imp = add_tex("assets/art/runner/textures/runner_snow_v1.webp")
            _, norm_imp = add_tex("assets/art/runner/textures/runner_day_surface_normal_v1.png", "compress/normal_map=1\n")
            _, bg_imp = add_tex("assets/art/ui/menu/home_background_portrait_v1.webp")
            _, atlas_imp = add_tex("assets/art/ui/menu/basecamp_home_icons_complete_v1.webp")

            receipt = diet.apply_web_diet_to_project(project, source_root=Path(tmp) / "src")
            self.assertFalse(legacy.exists())
            self.assertFalse(legacy_imp.exists())
            self.assertIn("assets/art/ui/loader_penguin_expedition_v1.png", receipt["legacy_exclusions"])
            self.assertTrue(fb.exists())
            self.assertIn("compress/mode=1", fb_imp.read_text())
            self.assertIn("process/size_limit=768", fb_imp.read_text())
            self.assertIn("compress/lossy_quality=0.88", runner_imp.read_text())
            self.assertIn("process/size_limit=768", runner_imp.read_text())
            self.assertIn("process/size_limit=512", norm_imp.read_text())
            self.assertIn("compress/mode=0", norm_imp.read_text())
            self.assertIn("compress/lossy_quality=0.85", bg_imp.read_text())
            self.assertIn("process/size_limit=960", bg_imp.read_text())
            self.assertIn("compress/lossy_quality=0.88", atlas_imp.read_text())
            self.assertIn("process/size_limit=0", atlas_imp.read_text())
            self.assertTrue(receipt["single_vram_etc2_applied"])
            presets = (project / "export_presets.cfg").read_text()
            self.assertIn("vram_texture_compression/for_desktop=false", presets)
            self.assertIn("vram_texture_compression/for_mobile=true", presets)

    def test_verify_web_diet_pack_catches_legacy_leak_and_duplicate_vram(self):
        with tempfile.TemporaryDirectory() as tmp:
            ok_pck = Path(tmp) / "ok.pck"
            _write_pck(ok_pck, {
                "assets/icons/web_release_icon.png": b"icon",
                ".godot/imported/runner_day_surface_normal_v1.png-" + "a" * 32 + ".etc2.ctex": b"tex",
            })
            r = diet.verify_web_diet_pack(
                ok_pck, startup_exclusions=("assets/icons/old.png",), max_pack_bytes=100_000
            )
            self.assertTrue(r["web_diet"])
            self.assertEqual(r["duplicate_vram_pairs"], 0)

            leak_pck = Path(tmp) / "leak.pck"
            _write_pck(leak_pck, {
                ".godot/imported/loader_penguin_expedition_v1.png-" + "b" * 32 + ".ctex": b"old",
            })
            with self.assertRaisesRegex(ValueError, "Excluded Web asset"):
                diet.verify_web_diet_pack(leak_pck, max_pack_bytes=100_000)

            dup_pck = Path(tmp) / "dup.pck"
            h = "c" * 32
            _write_pck(dup_pck, {
                f".godot/imported/foo.png-{h}.s3tc.ctex": b"1",
                f".godot/imported/foo.png-{h}.etc2.ctex": b"2",
            })
            with self.assertRaisesRegex(ValueError, "Duplicate VRAM"):
                diet.verify_web_diet_pack(dup_pck, max_pack_bytes=100_000)


if __name__ == "__main__":
    unittest.main()
