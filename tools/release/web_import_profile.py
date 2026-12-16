#!/usr/bin/env python3
"""Apply audited Web texture imports only to an isolated export project.

Never launches Godot, edits source images, or changes the primary checkout.
Profile pins source bytes, sampler settings, this helper and resulting CTEXs.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
from pathlib import Path
import re
import shutil
import struct

ROOT = Path(__file__).resolve().parents[2]
PROFILE = ROOT / "data/web/ui_import_profile.json"
ALLOWED_ROOTS = ("assets/art/ui/wardrobe_outfits_v1", "assets/art/ui/menu")
# WW12: exact first-download extension; do not admit entire new directories.
PAYLOAD12_PATHS = (
    "assets/art/ui/runner/inrun_v5/caught_background_desktop_v5.webp",
    "assets/art/ui/runner/inrun_v5/caught_background_portrait_v5.webp",
)
WARDROBE_ROOT = Path("assets/art/ui/wardrobe_outfits_v1")
COURSE_POSTER_ROOT = Path("assets/art/ui/course_posters")
COURSE_POSTERS = (
    "aurora_ascent_wave1.png",
    "cinder_coast_wave2.png",
    "glacier_gauntlet_wave1.png",
    "iceberg_bay_wave2.png",
    "sapphire_hollow_wave2.png",
    "waddle_school_wave1.png",
)
STARTUP_SPLASH = "assets/art/ui/menu/launch_screen_portrait_v1.png"
APP_ICON = "assets/icons/waddle_wars_app_icon_v4.png"
STARTUP_ART_EXCLUSIONS = (
    STARTUP_SPLASH,
    APP_ICON,
    "assets/icons/waddle_wars_app_icon_v2.png",
    "assets/icons/waddle_wars_app_icon_v3.png",
)
WEB_ICON_SOURCE = "web/icon-192.png"
WEB_ICON_DESTINATION = "assets/icons/web_release_icon.png"


def allowed_path(name: str) -> bool:
    path = Path(name)
    return (not path.is_absolute() and ".." not in path.parts
            and "\\" not in name and path.as_posix() == name
            and (name in PAYLOAD12_PATHS or (path.suffix == ".webp"
                 and any(path.is_relative_to(Path(root)) for root in ALLOWED_ROOTS))))


def sha(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def non_quality_settings(text: str) -> str:
    return re.sub(r"^compress/(mode|lossy_quality)=.*\n?", "", text, flags=re.M)


def load_profile(profile_path: Path = PROFILE) -> dict:
    profile = json.loads(Path(profile_path).read_text())
    if profile.get("schema_version") != 1 or profile.get("helper_sha256") != sha(Path(__file__)):
        raise ValueError("Web import profile/helper identity mismatch")
    if profile.get("pack_memory_helper_sha256") != sha(ROOT / "tools/release/web_pack_memory.py"):
        raise ValueError("Web pack memory helper identity mismatch")
    if profile.get("quality_gate") != {"min_ssim": 0.995, "min_psnr_db": 35.0, "max_alpha_error": 0}:
        raise ValueError("Web import quality gate mismatch")
    rows = profile.get("assets", [])
    names = [row.get("path", "") for row in rows]
    if not rows or len(rows) > 700 or names != sorted(set(names)):
        raise ValueError("Web import inventory must be nonempty, unique and sorted")
    extension = set(names) & set(PAYLOAD12_PATHS)
    if extension and extension != set(PAYLOAD12_PATHS):
        raise ValueError("Payload12 profile must admit exactly both caught-background textures")
    limit = profile.get("max_pack_bytes")
    if not isinstance(limit, int) or isinstance(limit, bool) or not 1 <= limit <= 220_000_000:
        raise ValueError("Invalid Web pack size budget")
    for row in rows:
        if not allowed_path(row["path"]):
            raise ValueError("Web import profile path outside audited UI scope")
        if not isinstance(row.get("quality"), (int, float)) or isinstance(row["quality"], bool) or not 0.9 <= row["quality"] <= 1:
            raise ValueError("Web import quality outside permitted range")
        if not isinstance(row.get("mipmaps"), bool):
            raise ValueError("Web import mipmap policy missing")
        for key in ("source_sha256", "sampler_settings_sha256", "imported_sha256"):
            if not re.fullmatch(r"[0-9a-f]{64}", row.get(key, "")):
                raise ValueError("Web import asset identity missing")
        imported = Path(row.get("imported_path", ""))
        if not imported.is_relative_to(Path(".godot/imported")) or ".." in imported.parts or imported.suffix != ".ctex":
            raise ValueError("Invalid imported texture path")
    return profile


def apply_to_project(project: Path, profile_path: Path = PROFILE, source_root: Path = ROOT) -> dict:
    project, source_root = Path(project).resolve(), Path(source_root).resolve()
    if project == source_root or project == ROOT.resolve():
        raise ValueError("Apply Web profile to an isolated export project only")
    if not (project / "project.godot").is_file():
        raise ValueError("Export project missing")
    profile = load_profile(profile_path)
    actual = sorted(p.relative_to(project).as_posix() for name in ALLOWED_ROOTS for p in (project / name).rglob("*.webp"))
    admitted_extra = {row["path"] for row in profile["assets"]} & set(PAYLOAD12_PATHS)
    actual = sorted(actual + [name for name in PAYLOAD12_PATHS if name in admitted_extra and (project / name).is_file()])
    if actual != [row["path"] for row in profile["assets"]]:
        raise ValueError("Web UI asset inventory changed; re-audit import profile")
    pending = []
    for row in profile["assets"]:
        source = project / row["path"]
        sidecar = source.with_name(source.name + ".import")
        if source.is_symlink() or sidecar.is_symlink() or not source.resolve().is_relative_to(project) or not sidecar.resolve().is_relative_to(project):
            raise ValueError("Export texture paths must stay inside isolated project")
        if sha(source) != row["source_sha256"]:
            raise ValueError("Texture source changed after Web import audit: " + row["path"])
        text = sidecar.read_text()
        sampler = hashlib.sha256(non_quality_settings(text).encode()).hexdigest()
        if sampler != row["sampler_settings_sha256"]:
            raise ValueError("Texture sampler/import settings changed after Web audit: " + row["path"])
        if len(re.findall(r"^compress/mode=[01]$", text, re.M)) != 1 or len(re.findall(r"^compress/lossy_quality=[0-9.]+$", text, re.M)) != 1:
            raise ValueError("Only uncompressed-VRAM Web imports can use this profile")
        if ("mipmaps/generate=true" in text) != row["mipmaps"]:
            raise ValueError("Texture mipmap contract changed")
        text = re.sub(r"^compress/mode=[01]$", "compress/mode=1", text, flags=re.M)
        text = re.sub(r"^compress/lossy_quality=[0-9.]+$", f'compress/lossy_quality={row["quality"]:g}', text, flags=re.M)
        pending.append((sidecar, text))
    # Validate whole inventory first; a stale last row cannot partially apply it.
    for path, text in pending:
        path.write_text(text)
    return {"schema_version": 1, "profile_sha256": sha(Path(profile_path)),
            "helper_sha256": sha(Path(__file__)), "profiled_textures": len(pending),
            "source_images_changed": False, "dimensions_alpha_mipmaps_preserved": True,
            "max_pack_bytes": profile["max_pack_bytes"]}


def optional_outfit_rows(profile: dict) -> list[dict]:
    outfits = [row for row in profile["assets"] if Path(row["path"]).is_relative_to(WARDROBE_ROOT)]
    bare = [row for row in outfits if row["path"].endswith("__none__none__none.webp")]
    if (len(outfits) != 480 or len(bare) != 8
            or any(Path(row["path"]).parent != WARDROBE_ROOT
                   or not re.fullmatch(r"body_[a-z0-9_]+\.webp", Path(row["path"]).name)
                   for row in outfits)):
        raise ValueError("Changed wardrobe inventory; review the optional Web payload split")
    return [row for row in outfits if not row["path"].endswith("__none__none__none.webp")]


def stage_optional_art(project: Path, build: Path, profile_path: Path, source_root: Path) -> dict:
    """Move optional Web art out of the export input after validating the full profile."""
    project, build, source_root = project.resolve(), build.resolve(), source_root.resolve()
    if (project in (source_root, ROOT.resolve(), build)
            or build.parent != project.parent or not (project / "project.godot").is_file()):
        raise ValueError("Stage optional Web art in an isolated candidate only")
    outfits = optional_outfit_rows(load_profile(profile_path))
    poster_dir = project / COURSE_POSTER_ROOT
    if tuple(sorted(path.name for path in poster_dir.glob("*.png"))) != COURSE_POSTERS:
        raise ValueError("Changed course poster inventory; review the optional Web payload split")
    paths = [project / row["path"] for row in outfits]
    paths.extend(poster_dir / name for name in COURSE_POSTERS)
    for path in paths:
        sidecar = path.with_name(path.name + ".import")
        if any(item.is_symlink() or not item.is_file() or not item.resolve().is_relative_to(project)
               for item in (path, sidecar)):
            raise ValueError(f"Missing or unsafe optional Web input: {path}")
    files = {}
    for row in outfits:
        asset = Path(row["path"])
        target = build / asset.name
        if target.exists() or target.is_symlink():
            raise ValueError(f"Optional Web asset conflicts with release output: {target.name}")
        shutil.copyfile(project / asset, target)
        digest = sha(target)
        if digest != row["source_sha256"]:
            raise ValueError(f"Optional Web asset differs from audited source: {asset}")
        files[target.name] = {"bytes": target.stat().st_size, "sha256": digest}
    # Strip only the isolated input. Godot never imports these textures for
    # the initial PCK, and native and authoring exports still see the sources.
    for path in paths:
        path.with_name(path.name + ".import").unlink()
        path.unlink()
    return {"outfits": files, "course_posters": list(COURSE_POSTERS),
            "bundled_bare_outfits": 8}


def trim_startup_art(project: Path, source_root: Path) -> dict:
    """Use the existing Web icon for Godot's fallback splash and icon."""
    project, source_root = project.resolve(), source_root.resolve()
    if project in (source_root, ROOT.resolve()) or not (project / "project.godot").is_file():
        raise ValueError("Trim Web startup art in an isolated candidate only")
    config = project / "project.godot"
    settings = config.read_text()
    for key, path in (("boot_splash/image", STARTUP_SPLASH), ("config/icon", APP_ICON)):
        original = f'{key}="res://{path}"'
        if settings.count(original + "\n") != 1:
            raise ValueError(f"Changed startup setting: {key}")
        settings = settings.replace(original, f'{key}="res://{WEB_ICON_DESTINATION}"')
    removed = [project / name for name in STARTUP_ART_EXCLUSIONS]
    sidecars = [path.with_name(path.name + ".import") for path in removed]
    for path in removed + sidecars:
        if path.is_symlink() or not path.is_file() or not path.resolve().is_relative_to(project):
            raise ValueError(f"Missing or unsafe Web startup asset: {path}")
    source = source_root / WEB_ICON_SOURCE
    icon = project / WEB_ICON_DESTINATION
    if source.is_symlink() or not source.is_file() or icon.exists() or icon.is_symlink():
        raise ValueError("Missing Web fallback icon or conflicting export path")
    shutil.copyfile(source, icon)
    config.write_text(settings)
    for path in removed + sidecars:
        path.unlink()
    return {"excluded": list(STARTUP_ART_EXCLUSIONS), "icon_source": WEB_ICON_SOURCE,
            "icon_path": WEB_ICON_DESTINATION, "icon_sha256": sha(icon)}


def verify_pack(pack: Path, profile_path: Path = PROFILE, *, release_scope_root: Path | None = None,
                split_optional_art: bool = False, trimmed_startup_art: bool = False) -> dict:
    """Verify every admitted payload, except explicitly proven release exclusions.

    Omitting release_scope_root retains the strict full-inventory contract.
    An explicit root must validate the complete reviewed release scope and the
    actual, unfiltered PCK directory before any profile row can be omitted.
    """
    pack = Path(pack)
    profile = load_profile(profile_path)
    if pack.stat().st_size > profile["max_pack_bytes"]:
        raise ValueError(f'Web pack exceeds audited budget: {pack.stat().st_size} > {profile["max_pack_bytes"]}')
    excluded = set()
    optional_paths = set()
    if split_optional_art:
        if release_scope_root is None:
            raise ValueError("Optional Web art requires verified release scope")
        optional_paths = {row["path"] for row in optional_outfit_rows(profile)}
        optional_paths.update(str(COURSE_POSTER_ROOT / name) for name in COURSE_POSTERS)
    scope_receipt = None
    if release_scope_root is not None:
        release_scope_root = Path(release_scope_root).resolve()
        helper = ROOT / "tools/art/release_scope.py"
        spec = importlib.util.spec_from_file_location("_web_import_release_scope", helper)
        scope = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(scope)
        excluded = set(scope.release_exclusion_paths(release_scope_root))
    verified = 0
    excluded_profile_paths = []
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
            # Include every entry, not only profiled textures: original files,
            # remaps and imported platform variants must all be absent.
            scope_receipt = scope.verify_release_package_entries(release_scope_root, entries)
            scope_receipt.update(source_root=str(release_scope_root), helper_sha256=sha(helper))
        resource_names = {name.removeprefix("res://") for name in entries}
        # Match originals, import/remap metadata, and all compiled variants
        # even if the exporter changes the Godot importer hash or suffix.
        omitted = optional_paths | (set(STARTUP_ART_EXCLUSIONS) if trimmed_startup_art else set())
        optional_basenames = {Path(path).name for path in omitted}
        for name in resource_names:
            original = name.removesuffix(".import").removesuffix(".remap")
            compiled = re.fullmatch(r"\.godot/imported/(.+)-[a-f0-9]{32}(?:\..+)?", name)
            if original in omitted or (compiled and compiled[1] in optional_basenames):
                raise ValueError("Optional Web art present in initial pack: " + name)
        if trimmed_startup_art and WEB_ICON_DESTINATION not in resource_names:
            raise ValueError("Web fallback icon missing from initial pack")
        excluded.update(optional_paths)
        for row in profile["assets"]:
            if row["path"] in excluded:
                if row["imported_path"] in resource_names:
                    raise ValueError("Excluded Web profile texture present in pack: " + row["path"])
                excluded_profile_paths.append(row["path"])
                continue
            if row["imported_path"] not in entries:
                raise ValueError("Profiled Web texture missing from pack: " + row["path"])
            offset, size, digest = entries[row["imported_path"]]
            stream.seek(offset)
            data = stream.read(size)
            if hashlib.md5(data).hexdigest() != digest or hashlib.sha256(data).hexdigest() != row["imported_sha256"]:
                raise ValueError("Web packed texture differs from admitted import: " + row["path"])
            verified += 1
    receipt = {"profile_sha256": sha(Path(profile_path)), "helper_sha256": sha(Path(__file__)),
            "pack_sha256": sha(pack), "pack_bytes": pack.stat().st_size,
            "max_pack_bytes": profile["max_pack_bytes"], "verified_textures": verified,
            "pack_entries": count}
    if scope_receipt is not None:
        receipt["release_scope"] = scope_receipt
        receipt["excluded_profile_paths"] = excluded_profile_paths
        receipt["excluded_profile_textures"] = len(excluded_profile_paths)
    if split_optional_art:
        receipt["optional_art_excluded"] = len(optional_paths)
    if trimmed_startup_art:
        receipt["startup_art_excluded"] = list(STARTUP_ART_EXCLUSIONS)
    return receipt
