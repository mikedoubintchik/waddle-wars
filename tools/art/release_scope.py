#!/usr/bin/env python3
"""Fail-closed exclusion contract for preserved, nonshipping QA art.

This is not an approval list. Full authoring validation still checks every file.
Exporters consume exact source paths; artifact verification also checks Godot's
original/import/remap names and imported payloads, including platform variants.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
from pathlib import Path, PurePosixPath
import re
from typing import Iterable


ROOT = Path(__file__).resolve().parents[2]
SCOPE_PATH = "data/art/release_scope.json"
FAMILIES = {"hero_penguin_v1": 7, "runner_day_kit_v1": 20,
            "glacier_gauntlet_v1": 52, "item_cache_v1": 7}
# Exact reviewed source-only/deferred UI records; never a caller-supplied list.
UI_EXCLUDED_IDS = {'legacy_menu_inventory_v11': ('legacy_texture_achievement_fish_badge_exact_v1', 'legacy_texture_achievement_mountain_badge_exact_v1', 'legacy_texture_achievement_penguin_badge_exact_v1', 'legacy_texture_adelie_fullbody_v1', 'legacy_texture_avalanche_front_v1', 'legacy_texture_base_achievements_icon_exact_v1', 'legacy_texture_base_credits_icon_exact_v1', 'legacy_texture_base_leaderboard_icon_exact_v1', 'legacy_texture_base_settings_icon_exact_v1', 'legacy_texture_base_shop_icon_exact_v1', 'legacy_texture_chinstrap_fullbody_v1', 'legacy_texture_coral_cta_blank_v1', 'legacy_texture_coral_shelf_blank_v1', 'legacy_texture_emperor_fullbody_v1', 'legacy_texture_gentoo_fullbody_v1', 'legacy_texture_home_fish_symbol_exact_v1', 'legacy_texture_ivory_snow_panel_blank_v1', 'legacy_texture_ivory_snow_shelf_blank_v1', 'legacy_texture_king_fullbody_v1', 'legacy_texture_little_blue_fullbody_v1', 'legacy_texture_macaroni_fullbody_v1', 'legacy_texture_missions_background_portrait_v1', 'legacy_texture_race_complete_wordmark_v1', 'legacy_texture_race_results_background_v1', 'legacy_texture_race_setup_background_v1', 'legacy_texture_rockhopper_fullbody_v1', 'legacy_texture_runner_results_desktop_background_v2', 'legacy_texture_settings_background_portrait_v1', 'legacy_texture_waddle_race_wordmark_v1'), 'menu_alignment_v4': ('race_wordmark_v4',), 'race_reference_regions_v1': ('missions_background_landscape_v3', 'race_flag_penguin_v1', 'race_mode_reference_v1', 'race_setup_background_landscape_v3'), 'runner_hud_v1': ('runner_hud_icons_v1',), 'runner_inrun_v4': ('caught_background_desktop_v1', 'caught_background_portrait_v1'), 'runner_menu_reference_v3': ('runner_hud_chrome_v2', 'runner_results_portrait_background_v3'), 'runner_painted_v1': ('runner_painted_ice_v1',), 'wardrobe_category_icons_v2': ('wardrobe_category_icons_v2',)}
GUARDED_SOURCES = {
    "scripts/ui/expedition_menu_style.gd": {'assets/art/ui/menu/race_complete_wordmark_v1.webp', 'assets/art/ui/menu/ivory_snow_shelf_blank_v1.webp', 'assets/art/ui/menu/chinstrap_fullbody_v1.webp', 'assets/art/ui/menu/macaroni_fullbody_v1.webp', 'assets/art/ui/runner/runner_hud_chrome_v2.webp', 'assets/art/ui/menu/runner_results_desktop_background_v2.webp', 'assets/art/ui/menu/little_blue_fullbody_v1.webp', 'assets/art/ui/menu/base_settings_icon_exact_v1.webp', 'assets/art/ui/menu/base_leaderboard_icon_exact_v1.webp', 'assets/art/ui/menu/waddle_race_wordmark_v1.webp', 'assets/art/ui/menu/achievement_fish_badge_exact_v1.webp', 'assets/art/ui/menu/rockhopper_fullbody_v1.webp', 'assets/art/ui/menu/home_fish_symbol_exact_v1.webp', 'assets/art/ui/menu/race_flag_penguin_v1.webp', 'assets/art/ui/menu/race_wordmark_v4.webp', 'assets/art/ui/menu/ivory_snow_panel_blank_v1.webp', 'assets/art/ui/menu/race_mode_reference_v1.png', 'assets/art/ui/runner/runner_hud_icons_v1.webp', 'assets/art/ui/menu/missions_background_landscape_v3.webp', 'assets/art/ui/menu/missions_background_portrait_v1.webp', 'assets/art/ui/menu/coral_cta_blank_v1.webp', 'assets/art/runner/avalanche_front_v1.png', 'assets/art/runner/textures/runner_painted_ice_v1.webp', 'assets/art/ui/menu/base_achievements_icon_exact_v1.webp', 'assets/art/ui/menu/emperor_fullbody_v1.webp', 'assets/art/ui/menu/gentoo_fullbody_v1.webp', 'assets/art/ui/menu/runner_results_portrait_background_v3.webp', 'assets/art/ui/menu/achievement_penguin_badge_exact_v1.webp', 'assets/art/ui/menu/race_setup_background_v1.webp', 'assets/art/ui/menu/race_setup_background_landscape_v3.webp', 'assets/art/ui/menu/wardrobe_category_icons_v2.webp', 'assets/art/ui/runner/inrun_v4/caught_background_portrait_v1.webp', 'assets/art/ui/menu/race_results_background_v1.webp', 'assets/art/ui/menu/coral_shelf_blank_v1.webp', 'assets/art/ui/menu/king_fullbody_v1.webp', 'assets/art/ui/runner/inrun_v4/caught_background_desktop_v1.webp', 'assets/art/ui/menu/base_shop_icon_exact_v1.webp', 'assets/art/ui/menu/adelie_fullbody_v1.webp', 'assets/art/ui/menu/settings_background_portrait_v1.webp', 'assets/art/ui/menu/achievement_mountain_badge_exact_v1.webp', 'assets/art/ui/menu/base_credits_icon_exact_v1.webp'},
    "scripts/ui/runner_hud_art.gd": {"assets/art/ui/runner/runner_hud_icons_v1.webp"},
    "scripts/ui/mode_select.gd": {'assets/art/ui/menu/race_wordmark_v4.webp', 'assets/art/ui/menu/race_mode_reference_v1.png', 'assets/art/ui/menu/race_flag_penguin_v1.webp', 'assets/art/ui/menu/race_setup_background_v1.webp', 'assets/art/ui/menu/race_setup_background_landscape_v3.webp'},
    "scripts/ui/results.gd": {"assets/art/ui/menu/race_complete_wordmark_v1.webp"},
    "scripts/characters/penguin_visual.gd": {
        "assets/art/characters/hero_penguin_v1.tscn",
    },
    "scripts/characters/hero_penguin_rig.gd": {
        "assets/art/characters/hero_penguin_v1_material.tres",
        "assets/art/characters/hero_penguin_v1_lod1.glb",
    },
    # These sources control dynamic paths/IDs or release entrypoints. Pin them
    # even where substring scanning finds no complete resource literal.
    "scripts/runner/runner_game.gd": set(),
    "scripts/art/art_catalog.gd": set(),
    "scripts/utilities/game_config.gd": set(),
    "scripts/utilities/scene_router.gd": set(),
    "scripts/gameplay/game.gd": set(),
    "scripts/courses/course_glacier.gd": {
        "assets/art/courses/glacier/materials/glacier_surface_v1.tres",
    },
    "scripts/gameplay/item_box.gd": {
        "assets/art/interactives/item_cache/item_cache_v1.tscn",
        "assets/art/interactives/item_cache/materials/item_cache_v1.tres",
    },
}


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _relative_path(value: object) -> str:
    if not isinstance(value, str) or not value or "\\" in value:
        raise ValueError("Release scope requires canonical relative paths")
    path = PurePosixPath(value)
    if path.is_absolute() or ".." in path.parts or str(path) != value:
        raise ValueError("Release scope path is not canonical and relative")
    return value


def load_scope(root: Path = ROOT) -> dict:
    root = Path(root).resolve()
    document = json.loads((root / SCOPE_PATH).read_text())
    if (not isinstance(document, dict)
            or set(document) != {"schema_version", "scope_id", "exclusions", "guarded_sources"}
            or document["schema_version"] != 1
            or document["scope_id"] != "qa_art_release_exclusions_v1"):
        raise ValueError("Invalid release art scope schema")
    expected = {}
    for family, count in {**FAMILIES, **{key: len(value) for key, value in UI_EXCLUDED_IDS.items()}}.items():
        fragment = json.loads((root / f"data/art/fragments/{family}.json").read_text())
        entries = fragment["runtime_assets"]
        if family in FAMILIES and len(entries) != count:
            raise ValueError(f"Release scope family inventory changed: {family}")
        if family in UI_EXCLUDED_IDS:
            wanted = set(UI_EXCLUDED_IDS[family])
            entries = [entry for entry in entries if entry["id"] in wanted]
            if len(entries) != len(wanted) or {entry["id"] for entry in entries} != wanted:
                raise ValueError(f"Release UI scope inventory changed: {family}")
        for entry in entries:
            if entry.get("production_ready") is not False:
                raise ValueError(f"Excluded QA asset must remain unapproved: {entry.get('id')}")
            expected[entry["id"]] = {
                "id": entry["id"], "family": family,
                "path": entry["path"].removeprefix("res://"), "sha256": entry["sha256"],
            }
    exclusions = document["exclusions"]
    if not isinstance(exclusions, list) or exclusions != [expected[key] for key in sorted(expected)]:
        raise ValueError("Release scope must cover exactly the 127 preserved deferred/QA assets")
    for entry in exclusions:
        name = _relative_path(entry["path"])
        path = root / name
        if (not name.startswith("assets/art/") or path.is_symlink()
                or not path.resolve().is_relative_to(root) or sha256(path) != entry["sha256"]):
            raise ValueError(f"Excluded QA asset hash/path mismatch: {name}")
    guards = document["guarded_sources"]
    if (not isinstance(guards, list) or any(not isinstance(entry, dict) for entry in guards)
            or [entry.get("path") for entry in guards] != sorted(GUARDED_SOURCES)):
        raise ValueError("Release scope requires the exact reviewed dependency guards")
    for entry in guards:
        name = _relative_path(entry["path"])
        if (set(entry) != {"path", "sha256", "allowed_resources"}
                or entry["allowed_resources"] != sorted(GUARDED_SOURCES[name])
                or sha256(root / name) != entry["sha256"]):
            raise ValueError(f"Release scope dependency guard changed: {name}")
    config_source = (root / "scripts/utilities/game_config.gd").read_text()
    if re.findall(r"^const RACE_VISIBLE_IN_MVP: bool = (true|false)$", config_source, re.M) != ["false"]:
        raise ValueError("Deferred race exclusions require RACE_VISIBLE_IN_MVP=false")
    style_source = (root / "scripts/ui/expedition_menu_style.gd").read_text()
    ui_lists = re.findall(r"^const QA_ONLY_MATERIAL_PATHS: PackedStringArray = \[(.*?)^\]$",
                          style_source, re.M | re.S)
    expected_ui = sorted("res://" + row["path"] for row in exclusions
                         if row["family"] in UI_EXCLUDED_IDS)
    if len(ui_lists) != 1 or re.findall(r'"(res://[^"\n]+)"', ui_lists[0]) != expected_ui:
        raise ValueError("Preserved UI runtime guard must match all exact 41 scoped paths")
    return document


def release_exclusion_paths(root: Path = ROOT) -> tuple[str, ...]:
    """Exact res-relative source filters; no wildcard or implicit approval."""
    try:
        return tuple(sorted(entry["path"] for entry in load_scope(root)["exclusions"]))
    except (OSError, KeyError, TypeError) as exc:
        raise ValueError(f"Invalid or missing release art scope: {exc}") from exc


def validate_preset_exclusions(text: str, paths: Iterable[str], label: str) -> list[str]:
    # Godot ConfigFile permits multiline quoted values (the web HTML header).
    # INI parsers reject those; naïve section regexes can read fake sections
    # inside them. Track quoted strings while extracting real preset headers.
    sections: dict[str, list[str]] = {}
    seen_sections: set[str] = set()
    current = ""
    quoted = False
    escaped = False
    errors = []
    for line in text.splitlines():
        if not quoted:
            header = re.fullmatch(r"\s*\[([^\]]+)\]\s*", line)
            if header:
                current = header.group(1)
                if current in seen_sections:
                    errors.append(f"{label}: duplicate section {current}")
                seen_sections.add(current)
                if re.fullmatch(r"preset\.\d+", current):
                    sections.setdefault(current, [])
            elif current in sections:
                match = re.fullmatch(r"\s*exclude_filter\s*=\s*(.*)", line)
                if match:
                    sections[current].append(match.group(1))
        for char in line:
            if escaped:
                escaped = False
            elif char == "\\" and quoted:
                escaped = True
            elif char == '"':
                quoted = not quoted
            elif char in ";#" and not quoted:
                break
        escaped = False
    if quoted:
        errors.append(f"{label}: unterminated quoted value")
    if not sections:
        return [f"{label}: no export presets"]
    for section, values in sections.items():
        if len(values) != 1:
            errors.append(f"{label}/{section}: requires exactly one exclude_filter")
            continue
        try:
            filters = set(json.loads(values[0]).split(","))
        except (ValueError, AttributeError):
            errors.append(f"{label}/{section}: invalid exclude_filter")
            continue
        # A broad glob is not proof of this explicit, reviewed scope contract.
        missing = sorted(set(paths) - filters)
        if missing:
            errors.append(f"{label}/{section}: missing exact QA art exclusions: {', '.join(missing)}")
    return errors


def _module(path: Path, name: str):
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise ValueError(f"Cannot load {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def validate_release_configuration(root: Path = ROOT) -> list[str]:
    """Read actual saved and generated presets; do not import/export with Godot."""
    root = Path(root).resolve()
    paths = release_exclusion_paths(root)
    errors = validate_preset_exclusions((root / "export_presets.cfg").read_text(), paths, "export_presets.cfg")
    native = _module(root / "tools/release/native_release.py", "_art_scope_native_release")
    config = native.read_config(root / "tools/release/native_release.json")
    for platform in ("android", "ios"):
        text = native.export_preset(config, platform, "0.0.1", 1, "ABCDE12345", source=root)
        errors.extend(validate_preset_exclusions(text, paths, f"generated {platform}"))
    return errors


def validate_dependencies(root: Path = ROOT) -> list[str]:
    """Reject unreviewed literal resource edges and every eager excluded import.

    Permitted lazy callers and dynamic activation gates are byte-pinned. Runtime
activation is additionally checked by the release-build guard fixture; package
membership is checked independently after export.
"""
    root = Path(root).resolve()
    document = load_scope(root)
    excluded = {entry["path"] for entry in document["exclusions"]}
    errors = []
    for directory in ("scripts", "scenes", "assets", "data"):
        for path in sorted((root / directory).rglob("*")):
            if not path.is_file() or path.suffix not in {".gd", ".tscn", ".tres", ".gdshader", ".gdshaderinc"}:
                continue
            name = path.relative_to(root).as_posix()
            if name in excluded:
                continue
            text = path.read_text()
            for target in excluded:
                resource = "res://" + target
                if resource not in text:
                    continue
                if target not in GUARDED_SOURCES.get(name, set()):
                    errors.append(f"Excluded QA art dependency leak: {name} -> {target}")
                if re.search(r"preload\s*\(\s*['\"]" + re.escape(resource) + r"['\"]", text):
                    errors.append(f"Eager excluded QA art preload: {name} -> {target}")
    return errors


def _resource_name(name: str) -> str:
    name = name.removeprefix("res://")
    # APK/AAB inventories may prefix the Godot resource root with a module.
    for marker in ("assets/art/", ".godot/imported/", ".godot/exported/"):
        at = name.find(marker)
        if at >= 0:
            name = name[at:]
            break
    return _relative_path(name)


def verify_release_package_entries(root: Path, names: Iterable[str]) -> dict:
    """Check exact inventory from PCK or every APK/AAB resource module.

Callers must supply the actual complete package inventory, not a filtered list.
An empty inventory is rejected. JSON scopes/provenance may remain in the pack;
excluded runtime source and its imported resources may not.
"""
    root = Path(root).resolve()
    paths = release_exclusion_paths(root)
    names = list(names)
    if not names or any(not isinstance(name, str) for name in names):
        raise ValueError("Actual nonempty release package inventory is required")
    normalized = [_resource_name(name) for name in names]
    leaks = set()
    imported = set()
    patterns = []
    for name in paths:
        sidecar = root / (name + ".import")
        if sidecar.is_file():
            imported.update(re.findall(r'"res://(\.godot/imported/[^"\n]+)"', sidecar.read_text()))
        # Import settings differ by target; match all variants of this source's
        # Godot importer key, rather than only the current host's .ctex suffix.
        patterns.append(re.compile(r"^\.godot/imported/" + re.escape(Path(name).name)
                                   + r"-[0-9a-f]{32}(?:\.|$)"))
        # Godot converts .tscn/.tres resources to .scn/.res and may omit the
        # original remap. Inspect those independent exported payload names too.
        patterns.append(re.compile(r"^\.godot/exported/(?:[^/]+/)*export-[0-9a-f]{32}-"
                                   + re.escape(Path(name).stem) + r"\.(?:scn|res)$"))
    for name in normalized:
        if (any(name == source or name.startswith(source + ".") for source in paths)
                or name in imported or any(pattern.match(name) for pattern in patterns)):
            leaks.add(name)
    if leaks:
        raise ValueError("Excluded QA art present in release package: " + ", ".join(sorted(leaks)))
    return {"scope_sha256": sha256(root / SCOPE_PATH), "excluded_originals": len(paths),
            "package_entries_checked": len(names), "excluded_original_or_import_leaks": [],
            "pass": True}


def verify_release_pck(root: Path, pack: Path) -> dict:
    module = _module(Path(root) / "tools/art/ui_texture_imports.py", "_art_scope_pack_reader")
    result = verify_release_package_entries(root, module.pack_entries(Path(pack)).keys())
    result.update(pack=str(pack), pack_sha256=sha256(Path(pack)))
    return result
