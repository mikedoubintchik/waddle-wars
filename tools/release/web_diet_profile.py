#!/usr/bin/env python3
"""Apply the <50 MB Web asset diet & legacy-art strip to an isolated export copy.

Kept separate from web_import_profile.py so data/web/ui_import_profile.json's
pinned helper_sha256 stays valid. Never modifies source images, repo .import
sidecars, or native/authoring exports.
"""
from __future__ import annotations

import hashlib
import importlib.util
from pathlib import Path
import re
import struct

ROOT = Path(__file__).resolve().parents[2]
MAX_DIET_PACK_BYTES = 50_000_000

# Dead or Web-unused legacy textures stripped from the isolated Web export copy.
# feedback_penguin_v1.png is intentionally kept (used by scripts/ui/feedback_form.gd).
WEB_LEGACY_EXCLUSIONS = (
    "assets/art/ui/loader_penguin_expedition_v1.png",
    "assets/art/ui/title_expedition_landscape_v1.png",
    "assets/art/ui/title_expedition_portrait_v1.png",
    "assets/art/ui/runner/daily_trail_title_v2.png",
    "assets/art/ui/waddle_wars_wordmark_v2.png",
    "assets/art/ui/waddle_wars_wordmark_v3.png",
    "assets/art/ui/waddle_wars_wordmark_v4.png",
)

# Textures with hardcoded pixel Rect2 crops in AtlasTexture must keep native dimensions.
# Mirrors ATLAS_PROTECTED_SUBSTRINGS in tools/marketing/build_crazygames_portal.py.
ATLAS_PROTECTED_SUBSTRINGS = (
    "atlas",
    "icons",
    "capsule",
    "card",
    "title",
    "wordmark",
    "panel",
    "journal",
    "gesture",
    "banner",
    "button",
    "exact",
    "logo",
    "chrome",
    "action_icon",
    "menu_v2",
    "select_cards",
    "runner_end",
    "wardrobe",
    "hud_reference_surfaces",
    "runner_surfaces",
    "mission_penguin_marker",
    "loader_track",
    "plaque",
    "heart_spent",
    "coral_cta",
    "coral_shelf",
    "ivory_snow_shelf",
)


def _sha256(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def _set_param(text: str, key: str, value: str) -> str:
    pattern = re.compile(rf"^{re.escape(key)}=.*$", re.M)
    replacement = f"{key}={value}"
    if pattern.search(text):
        return pattern.sub(replacement, text, count=1)
    return text.rstrip() + f"\n{replacement}\n"


def _apply_single_vram_format(presets_path: Path) -> bool:
    if not presets_path.is_file():
        return False
    text = presets_path.read_text(encoding="utf-8")
    updated = _set_param(text, "vram_texture_compression/for_desktop", "false")
    updated = _set_param(updated, "vram_texture_compression/for_mobile", "true")
    changed = updated != text
    if changed:
        presets_path.write_text(updated, encoding="utf-8")
    return changed


def apply_web_diet_to_project(project: Path, source_root: Path = ROOT) -> dict:
    """Strip dead legacy Web art, drop duplicate S3TC VRAM, and apply Lossy WebP caps.

    Operates strictly inside an isolated export copy (`project`).
    """
    project = Path(project).resolve()
    source_root = Path(source_root).resolve()
    if project in (source_root, ROOT.resolve()) or not (project / "project.godot").is_file():
        raise ValueError("Apply Web diet to an isolated export project only")

    removed_legacy: list[str] = []
    for rel in WEB_LEGACY_EXCLUSIONS:
        target = project / rel
        sidecar = target.with_name(target.name + ".import")
        if target.exists() or target.is_symlink():
            if target.is_symlink() or not target.resolve().is_relative_to(project):
                raise ValueError(f"Unsafe legacy Web exclusion path: {rel}")
            target.unlink()
            removed_legacy.append(rel)
        if sidecar.exists() or sidecar.is_symlink():
            if sidecar.is_symlink() or not sidecar.resolve().is_relative_to(project):
                raise ValueError(f"Unsafe legacy Web sidecar path: {rel}.import")
            sidecar.unlink()

    stats = {
        "lossy_webp_rewritten": 0,
        "resized_768_runner": 0,
        "resized_960_backdrops": 0,
        "resized_768_other": 0,
        "normal_orm_512": 0,
        "atlas_full_res_kept": 0,
    }
    art_root = project / "assets/art"
    if art_root.is_dir():
        for sidecar in sorted(art_root.rglob("*.import")):
            src = sidecar.with_suffix("")
            if not src.is_file() or src.suffix.lower() not in (".png", ".webp"):
                continue
            rel = src.relative_to(project).as_posix()
            name_lower = src.name.lower()
            text = sidecar.read_text(encoding="utf-8")
            if 'importer="texture"' not in text:
                continue

            if "_normal_" in name_lower or "_orm_" in name_lower or "compress/normal_map=1" in text:
                text = _set_param(text, "process/size_limit", "512")
                stats["normal_orm_512"] += 1
                sidecar.write_text(text, encoding="utf-8")
                continue

            text = _set_param(text, "compress/mode", "1")
            text = _set_param(text, "detect_3d/compress_to", "0")
            is_atlas = any(tok in name_lower for tok in ATLAS_PROTECTED_SUBSTRINGS)
            if is_atlas:
                text = _set_param(text, "compress/lossy_quality", "0.88")
                text = _set_param(text, "process/size_limit", "0")
                stats["atlas_full_res_kept"] += 1
            elif rel.startswith("assets/art/runner/"):
                text = _set_param(text, "compress/lossy_quality", "0.88")
                text = _set_param(text, "process/size_limit", "768")
                stats["resized_768_runner"] += 1
            elif "background" in name_lower or "wide" in name_lower:
                text = _set_param(text, "compress/lossy_quality", "0.85")
                text = _set_param(text, "process/size_limit", "960")
                stats["resized_960_backdrops"] += 1
            else:
                text = _set_param(text, "compress/lossy_quality", "0.88")
                text = _set_param(text, "process/size_limit", "768")
                stats["resized_768_other"] += 1

            sidecar.write_text(text, encoding="utf-8")
            stats["lossy_webp_rewritten"] += 1

    single_vram = _apply_single_vram_format(project / "export_presets.cfg")
    return {
        "schema_version": 1,
        "helper_sha256": _sha256(Path(__file__)),
        "legacy_exclusions": removed_legacy,
        "single_vram_etc2_applied": single_vram,
        "stats": stats,
        "max_pack_bytes": MAX_DIET_PACK_BYTES,
    }


def _find_duplicate_vram_pairs(resource_names: set[str]) -> list[str]:
    s3tc = set()
    etc2 = set()
    for name in resource_names:
        m = re.fullmatch(r"\.godot/imported/(.+-[a-f0-9]{32})\.(s3tc|etc2)\.ctex", name)
        if not m:
            continue
        if m.group(2) == "s3tc":
            s3tc.add(m.group(1))
        else:
            etc2.add(m.group(1))
    return sorted(s3tc & etc2)


def verify_web_diet_pack(
    pack: Path,
    *,
    release_scope_root: Path | None = None,
    optional_paths: set[str] | None = None,
    startup_exclusions: tuple[str, ...] = (),
    icon_destination: str = "assets/icons/web_release_icon.png",
    max_pack_bytes: int = MAX_DIET_PACK_BYTES,
) -> dict:
    """Verify the dieted Web PCK meets size, scope, exclusion, and single-VRAM invariants."""
    pack = Path(pack)
    pack_bytes = pack.stat().st_size
    if pack_bytes > max_pack_bytes:
        raise ValueError(f"Web diet pack exceeds budget: {pack_bytes} > {max_pack_bytes}")

    scope_receipt = None
    with pack.open("rb") as stream:
        magic, version, _major, _minor, _patch, flags, base, directory = struct.unpack("<6I2Q", stream.read(40))
        if magic != 0x43504447 or version != 4 or flags != 2:
            raise ValueError("Unsupported Web PCK format")
        stream.seek(directory)
        count = struct.unpack("<I", stream.read(4))[0]
        entries = {}
        for _ in range(count):
            length = struct.unpack("<I", stream.read(4))[0]
            name = stream.read(length).rstrip(b"\0").decode()
            offset, size = struct.unpack("<QQ", stream.read(16))
            digest = stream.read(16).hex()
            entry_flags = struct.unpack("<I", stream.read(4))[0]
            if offset + base + size > directory or name in entries or entry_flags:
                raise ValueError("Invalid Web PCK directory")
            entries[name] = (offset + base, size, digest)

    if release_scope_root is not None:
        release_scope_root = Path(release_scope_root).resolve()
        helper = ROOT / "tools/art/release_scope.py"
        spec = importlib.util.spec_from_file_location("_web_diet_release_scope", helper)
        scope = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(scope)
        scope_receipt = scope.verify_release_package_entries(release_scope_root, entries)
        scope_receipt.update(source_root=str(release_scope_root), helper_sha256=_sha256(helper))

    resource_names = {name.removeprefix("res://") for name in entries}
    omitted = set(optional_paths or ()) | set(startup_exclusions) | set(WEB_LEGACY_EXCLUSIONS)
    omitted_basenames = {Path(path).name for path in omitted}
    for name in sorted(resource_names):
        original = name.removesuffix(".import").removesuffix(".remap")
        compiled = re.fullmatch(r"\.godot/imported/(.+)-[a-f0-9]{32}(?:\..+)?", name)
        if original in omitted or (compiled and compiled[1] in omitted_basenames):
            raise ValueError("Excluded Web asset present in initial pack: " + name)

    if startup_exclusions and icon_destination not in resource_names:
        raise ValueError("Web fallback icon missing from initial pack")

    dup_vram = _find_duplicate_vram_pairs(resource_names)
    if dup_vram:
        raise ValueError(f"Duplicate VRAM texture pairs present in Web pack: {dup_vram}")

    receipt = {
        "helper_sha256": _sha256(Path(__file__)),
        "pack_sha256": _sha256(pack),
        "pack_bytes": pack_bytes,
        "max_pack_bytes": max_pack_bytes,
        "pack_entries": count,
        "duplicate_vram_pairs": 0,
        "legacy_exclusions_checked": list(WEB_LEGACY_EXCLUSIONS),
        "optional_art_excluded": len(optional_paths or ()),
        "startup_art_excluded": list(startup_exclusions),
        "verified_textures": 0,
        "web_diet": True,
    }
    if scope_receipt is not None:
        receipt["release_scope"] = scope_receipt
    return receipt
