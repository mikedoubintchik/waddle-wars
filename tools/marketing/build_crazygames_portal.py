#!/usr/bin/env python3
"""Build an isolated CrazyGames (< 50 MB initial gzip-6) HTML5 portal ZIP.

Runs inside a sealed tools/storage/build_batch.py batch (`platform: web`).
Never edits source files, import sidecars, web_import_profile.py, or
data/web/ui_import_profile.json in the main repository checkout.
"""
from __future__ import annotations

import argparse
import datetime as dt
import gzip
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import zipfile

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_ZIP = ROOT / "docs/review/crazygames-size-plan-20261217/waddle-wars-crazygames-html5.zip"
DEFAULT_RECEIPT = ROOT / "docs/review/crazygames-size-plan-20261217/crazygames-build-receipt.json"
MAX_INITIAL_GZIP_BYTES = 50_000_000

WEB_STATIC_PATTERNS = (
    "manifest.webmanifest",
    "icon-*.png",
    "favicon*",
    "apple-touch-icon.png",
    "loader-*-v3.webp",
)

PORTAL_EXTRA_EXCLUSIONS = (
    "assets/art/ui/loader_penguin_expedition_v1.png",
    "assets/art/ui/title_expedition_landscape_v1.png",
    "assets/art/ui/title_expedition_portrait_v1.png",
    "assets/art/ui/menu/feedback_penguin_v1.png",
    "assets/art/ui/runner/daily_trail_title_v2.png",
    "assets/art/ui/waddle_wars_wordmark_v2.png",
    "assets/art/ui/waddle_wars_wordmark_v3.png",
    "assets/art/ui/waddle_wars_wordmark_v4.png",
)

# Textures with hardcoded pixel Rect2 crops in AtlasTexture must keep native dimensions.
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
)


def load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise ImportError(f"Cannot load module {name} from {path}")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def sha256_file(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def set_import_param(text: str, key: str, value: str) -> str:
    pattern = re.compile(rf"^{re.escape(key)}=.*$", re.M)
    replacement = f"{key}={value}"
    if pattern.search(text):
        return pattern.sub(replacement, text, count=1)
    return text.rstrip() + f"\n{replacement}\n"


def apply_crazygames_import_profile(project: Path) -> dict:
    """Apply lossy WebP compression & safe dimension caps only inside `project`."""
    stats = {
        "lossy_webp_rewritten": 0,
        "resized_768_runner": 0,
        "resized_960_backdrops": 0,
        "normal_orm_512": 0,
        "atlas_full_res_kept": 0,
    }
    art_root = project / "assets/art"
    for sidecar in sorted(art_root.rglob("*.import")):
        src = sidecar.with_suffix("")
        if not src.is_file() or src.suffix.lower() not in (".png", ".webp"):
            continue
        rel = src.relative_to(project).as_posix()
        name_lower = src.name.lower()
        text = sidecar.read_text(encoding="utf-8")
        if 'importer="texture"' not in text:
            continue

        # Normal/ORM maps in 3D stay VRAM compressed (single ETC2 format via export preset) at 512px
        if "_normal_" in name_lower or "_orm_" in name_lower or "compress/normal_map=1" in text:
            text = set_import_param(text, "process/size_limit", "512")
            stats["normal_orm_512"] += 1
            sidecar.write_text(text, encoding="utf-8")
            continue

        # Switch all other 2D/3D textures in portal copy to Lossy WebP
        text = set_import_param(text, "compress/mode", "1")
        text = set_import_param(text, "detect_3d/compress_to", "0")

        is_atlas_protected = any(tok in name_lower for tok in ATLAS_PROTECTED_SUBSTRINGS)
        if rel.startswith("assets/art/runner/") and not is_atlas_protected:
            text = set_import_param(text, "compress/lossy_quality", "0.86")
            text = set_import_param(text, "process/size_limit", "768")
            stats["resized_768_runner"] += 1
        elif ("background" in name_lower or "wide" in name_lower) and not is_atlas_protected:
            text = set_import_param(text, "compress/lossy_quality", "0.82")
            text = set_import_param(text, "process/size_limit", "960")
            stats["resized_960_backdrops"] += 1
        else:
            # Keep full pixel dimensions for AtlasTexture atlases, icons, and wardrobe cards
            text = set_import_param(text, "compress/lossy_quality", "0.85")
            text = set_import_param(text, "process/size_limit", "0")
            if is_atlas_protected:
                stats["atlas_full_res_kept"] += 1

        sidecar.write_text(text, encoding="utf-8")
        stats["lossy_webp_rewritten"] += 1
    return stats


def rewrite_crazygames_index(html: str, build_id: str) -> str:
    """Apply CrazyGames SDK v3, strip external store/auth/telemetry links, and keep relative paths."""
    out = re.sub(r'<base\s+href=["\'][^"\']*["\']\s*/?>\s*\n?', "", html, count=1, flags=re.IGNORECASE)
    out = re.sub(
        r'"ensureCrossOriginIsolationHeaders"\s*:\s*true',
        '"ensureCrossOriginIsolationHeaders":false',
        out,
    )

    # Inject CrazyGames SDK v3 script + safe init shim into <head>
    sdk_head = (
        '<script src="https://sdk.crazygames.com/crazygames-sdk-v3.js"></script>\n'
        "<script>\n"
        "(function () {\n"
        "  try {\n"
        "    if (window.CrazyGames && window.CrazyGames.SDK && typeof window.CrazyGames.SDK.init === 'function') {\n"
        "      Promise.resolve(window.CrazyGames.SDK.init()).catch(function () {});\n"
        "    }\n"
        "  } catch (_e) {}\n"
        "})();\n"
        "</script>"
    )
    out = out.replace("<head>", f"<head>\n{sdk_head}", 1)

    # Fire loadingStart() inside the boot layer mount()
    out = out.replace(
        "document.body.appendChild(layer);",
        "document.body.appendChild(layer);\n"
        "    try { if (window.CrazyGames && window.CrazyGames.SDK && window.CrazyGames.SDK.game && typeof window.CrazyGames.SDK.game.loadingStart === 'function') { window.CrazyGames.SDK.game.loadingStart(); } } catch (_e) {}",
        1,
    )

    # Replace WaddleAnalytics inline block with safe no-op stub
    analytics_stub = (
        "<!-- WADDLE_ANALYTICS_START -->\n"
        "<script>\n"
        "window.WaddleAnalytics = Object.freeze({\n"
        "  track: function () { return false; },\n"
        "  setConsent: function () { return false; },\n"
        "  loaderFailure: function () {},\n"
        "  loaderStage: function () { return false; },\n"
        "  markAppOpen: function () { return false; },\n"
        "  onConsentChange: function () {},\n"
        "  isQA: function () { return true; },\n"
        "  setBuild: function () {},\n"
        '  getContext: function () { return { consent: "off" }; }\n'
        "});\n"
        "</script>\n"
        "<!-- WADDLE_ANALYTICS_END -->"
    )
    out, analytics_count = re.subn(
        r"<!-- WADDLE_ANALYTICS_START -->.*?<!-- WADDLE_ANALYTICS_END -->",
        analytics_stub,
        out,
        count=1,
        flags=re.DOTALL,
    )
    if analytics_count != 1:
        raise ValueError("Could not replace WADDLE_ANALYTICS block in portal index.html")

    # Replace Clerk auth block with signed-out stub
    clerk_stub = (
        "<script>\n"
        "window.__ww_auth = {\n"
        '  ready: true, signedIn: false, name: "", token: "", loading: false,\n'
        '  error: "", identityEpoch: 0, version: 1,\n'
        '  signIn: function () { this.error = "unavailable"; this.version += 1; },\n'
        "  signOut: function () {}\n"
        "};\n"
        "</script>"
    )
    out, clerk_count = re.subn(
        r"<script>\s*// Optional Clerk auth for the global leaderboard\..*?</script>",
        clerk_stub,
        out,
        count=1,
        flags=re.DOTALL,
    )
    if clerk_count != 1:
        raise ValueError("Could not replace Clerk auth block in portal index.html")

    # Strip App Store / Google Play links from #ww-loader-fallback for CrazyGames compliance
    out = out.replace(
        "try enabling it, switching browsers, or playing our free mobile app.",
        "try enabling it or switching to a WebGL 2 compatible browser.",
    )
    out = out.replace(
        "Try another browser or play our free mobile app.",
        "Try another supported browser.",
    )
    out = out.replace(
        "Try an updated version of Chrome, Safari, or Firefox, or play our free mobile app.",
        "Try an updated version of Chrome, Safari, or Firefox.",
    )
    out = out.replace(
        "Check your connection and try again, or play our free mobile app.",
        "Check your connection and try again.",
    )

    store_block_pattern = re.compile(
        r"var apple = storeLink\(.*?if \(copy\.retryFirst\) \{.*?\} else \{.*?\}",
        re.DOTALL,
    )
    out, store_count = store_block_pattern.subn("actions.appendChild(retry);", out, count=1)
    if store_count != 1:
        raise ValueError("Could not strip App Store / Google Play buttons from #ww-loader-fallback")
    out = out.replace(
        "copy.retryFirst ? 'ww-fallback-primary' : 'ww-fallback-secondary'",
        "'ww-fallback-primary'",
    )

    # Remove external play.waddlewars.io og/twitter meta references
    out = out.replace("https://play.waddlewars.io/share.png", "icon-512.png")
    out = out.replace("https://play.waddlewars.io/", "./")

    for forbidden in (
        "<base ",
        "clerk.browser.js",
        "clerk.waddlewars.io",
        "pk_live_",
        "stunning-hen-13",
        "apps.apple.com",
        "play.google.com",
        "play.waddlewars.io",
        '"ensureCrossOriginIsolationHeaders":true',
    ):
        if forbidden in out:
            raise ValueError(f"CrazyGames portal index.html still contains forbidden token: {forbidden}")
    if "crazygames-sdk-v3.js" not in out or "loadingStart" not in out:
        raise ValueError("CrazyGames SDK v3 hooks missing from portal index.html")
    return out


def build_crazygames(
    out: Path,
    godot: str,
    zip_out: Path,
    receipt_out: Path,
) -> dict:
    release_dir = str(ROOT / "tools/release")
    if release_dir not in sys.path:
        sys.path.insert(0, release_dir)
    prepare_web = load_module("cg_prepare_web", ROOT / "tools/release/prepare_web_release.py")
    web_preset = load_module("cg_web_preset", ROOT / "tools/qa/runner_web_perf.py")
    import_profile = load_module("cg_import_profile", ROOT / "tools/release/web_import_profile.py")
    pack_memory = load_module("cg_pack_memory", ROOT / "tools/release/web_pack_memory.py")
    startup_loader = load_module("cg_startup_loader", ROOT / "tools/release/web_startup_loader.py")
    serial_import = load_module("cg_serial_import", ROOT / "tools/release/serial_import.py")
    release_channels = load_module("cg_native_release", ROOT / "tools/release/native_release.py")
    audit_mod = load_module("cg_audit_pck", ROOT / "docs/review/crazygames-size-plan-20261217/audit_pck_size.py")

    scope = load_module("cg_release_scope", ROOT / "tools/art/release_scope.py")
    scope.load_scope(ROOT)

    build_id = "crazygames-" + dt.datetime.now(dt.timezone.utc).strftime("%Y%m%d-%H%M%S")
    out.mkdir(parents=True, exist_ok=True)
    project = out / "project"
    build = out / "build"
    if project.exists():
        shutil.rmtree(project)
    if build.exists():
        shutil.rmtree(build)
    (out / "serial-import.json").unlink(missing_ok=True)
    project.mkdir(parents=True)
    build.mkdir(parents=True)

    for name in ("assets", "data", "scenes", "scripts", "addons"):
        if (ROOT / name).exists():
            if sys.platform == "darwin":
                subprocess.run(["cp", "-cR", str(ROOT / name), str(project / name)], check=True)
            else:
                shutil.copytree(ROOT / name, project / name)
    shutil.copy2(ROOT / "project.godot", project / "project.godot")

    # Stamp BUILD_ID and PORTAL_BUILD = true only in the isolated copy
    config_path = project / "scripts/utilities/game_config.gd"
    config_src = config_path.read_text(encoding="utf-8")
    stamped, count_id = re.subn(
        r'^const BUILD_ID: String = "[^"]*"$',
        f'const BUILD_ID: String = "{build_id}"',
        config_src,
        flags=re.M,
    )
    stamped, count_portal = re.subn(
        r"^const PORTAL_BUILD: bool = false$",
        "const PORTAL_BUILD: bool = true",
        stamped,
        flags=re.M,
    )
    if count_id != 1 or count_portal != 1:
        raise ValueError("Failed to stamp BUILD_ID / PORTAL_BUILD in isolated game_config.gd")
    config_path.write_text(stamped, encoding="utf-8")

    # Configure isolated export_presets.cfg: single ETC2 VRAM format + extra portal exclusions
    sections = web_preset._preset_sections((ROOT / "export_presets.cfg").read_text(encoding="utf-8"))
    preset_head = sections["preset.4"]
    preset_opts = sections["preset.4.options"]
    extra_csv = ",".join(PORTAL_EXTRA_EXCLUSIONS)
    preset_head, excl_count = re.subn(
        r'^(exclude_filter="[^"]*)"$',
        rf'\1,{extra_csv}"',
        preset_head,
        flags=re.M,
    )
    if excl_count != 1:
        raise ValueError("Failed to extend exclude_filter in isolated export_presets.cfg")
    preset_opts = re.sub(
        r"^vram_texture_compression/for_desktop=true$",
        "vram_texture_compression/for_desktop=false",
        preset_opts,
        flags=re.M,
    )
    preset_opts = re.sub(
        r"^vram_texture_compression/for_mobile=false$",
        "vram_texture_compression/for_mobile=true",
        preset_opts,
        flags=re.M,
    )
    (project / "export_presets.cfg").write_text(
        "[preset.0]\n" + preset_head + "\n[preset.0.options]\n" + preset_opts,
        encoding="utf-8",
    )

    # Apply existing optional-art / startup-art staging (then clear staged lazy body_*.webp from build/)
    optional_art = import_profile.stage_optional_art(
        project, build, project / "data/web/ui_import_profile.json", ROOT
    )
    for staged_name in optional_art["outfits"]:
        (build / staged_name).unlink(missing_ok=True)
    startup_art = import_profile.trim_startup_art(project, ROOT)

    # Apply CrazyGames-specific lossy WebP & dimension caps in isolated copy
    import_stats = apply_crazygames_import_profile(project)

    release_channels.stamp_leaderboard_environment(project, "production")

    export_receipt = []
    for phase, args in [("import", ["--import"]), ("export", ["--export-release", "Web", str(build / "index.html")])]:
        began = time.monotonic()
        log_path = out / f"{phase}.log"
        cmd = [godot, "--headless", "--audio-driver", "Dummy", "--path", str(project), *args]
        with log_path.open("w", encoding="utf-8") as stream:
            if phase == "import":
                with serial_import.isolated_serial_import(project, ROOT, out / "serial-import.json") as rec:
                    proc = subprocess.run(cmd, stdout=stream, stderr=subprocess.STDOUT, timeout=1200)
                    rec["exit_code"] = proc.returncode
            else:
                proc = subprocess.run(cmd, stdout=stream, stderr=subprocess.STDOUT, timeout=1200)
        text = log_path.read_text(encoding="utf-8", errors="replace")
        okay = proc.returncode == 0 and "SCRIPT ERROR:" not in text and not re.search(r"^ERROR:", text, re.M)
        export_receipt.append({
            "phase": phase,
            "code": proc.returncode,
            "seconds": round(time.monotonic() - began, 2),
            "log_sha256": sha256_file(log_path),
            "ok": okay,
        })
        if not okay:
            raise RuntimeError(f"CrazyGames {phase} failed; see {log_path}")

    # Verify no excluded QA/deferred art leaked into PCK
    packed_entries = load_module("cg_ui_tex", ROOT / "tools/art/ui_texture_imports.py").pack_entries(build / "index.pck")
    scope_receipt = scope.verify_release_package_entries(ROOT, packed_entries.keys())

    # Apply JS loader & pack memory patches
    memory_receipt = pack_memory.apply(build / "index.js")
    startup_receipt = startup_loader.apply(build / "index.js")

    html = (build / "index.html").read_text(encoding="utf-8")
    html = prepare_web.defer_fallback_splash(html)
    html = rewrite_crazygames_index(html, build_id)
    (build / "index.html").write_text(html, encoding="utf-8")

    # Copy required static loader/icon files (no share.png, no analytics.js, no oauth-*.html)
    for pattern in WEB_STATIC_PATTERNS:
        for path in (ROOT / "web").glob(pattern):
            shutil.copy2(path, build / path.name)

    # Validate every inline <script> with node --check
    for idx, script in enumerate(re.findall(r"<script[^>]*>(.*?)</script>", html, re.S)):
        if not script.strip():
            continue
        tmp_js = out / f"script-{idx}.js"
        tmp_js.write_text(script, encoding="utf-8")
        subprocess.run(["node", "--check", str(tmp_js)], check=True, capture_output=True)
        tmp_js.unlink(missing_ok=True)

    # Package CrazyGames ZIP
    zip_out.parent.mkdir(parents=True, exist_ok=True)
    zip_files = []
    with zipfile.ZipFile(zip_out, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for path in sorted(p for p in build.rglob("*") if p.is_file()):
            rel = path.relative_to(build).as_posix()
            zf.write(path, rel)
            zip_files.append(rel)

    with zipfile.ZipFile(zip_out, "r") as zf:
        bad = zf.testzip()
        if bad is not None:
            raise RuntimeError(f"Corrupt ZIP entry: {bad}")

    # Clean up heavy intermediate project/ copy to preserve disk headroom (>15 GiB)
    shutil.rmtree(project)

    # Run PCK & transfer byte audit directly on the CrazyGames ZIP
    meta, records = audit_mod.inspect_pck_from_zip(zip_out)
    report = audit_mod.analyze(meta, records)
    initial_gz = report["initial_transfer"]["total_initial_gzip6_bytes"]
    if initial_gz >= MAX_INITIAL_GZIP_BYTES:
        raise RuntimeError(
            f"CrazyGames initial transfer {initial_gz / 1e6:.2f} MB exceeds 50.00 MB cap"
        )

    receipt = {
        "schema": 1,
        "build_id": build_id,
        "created_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "zip_path": str(zip_out),
        "zip_sha256": sha256_file(zip_out),
        "zip_bytes": zip_out.stat().st_size,
        "zip_file_count": len(zip_files),
        "zip_files": zip_files,
        "import_stats": import_stats,
        "startup_art_excluded": startup_art["excluded"],
        "portal_extra_exclusions": list(PORTAL_EXTRA_EXCLUSIONS),
        "export_phases": export_receipt,
        "release_scope": scope_receipt,
        "pack_memory": memory_receipt,
        "startup_loader": startup_receipt,
        "duplicate_vram_pairs": report["duplicate_vram_pairs"]["pair_count"],
        "sizes": {
            "pck_raw_bytes": report["pck_totals"]["pck_file_raw_bytes"],
            "pck_gzip6_bytes": report["pck_totals"]["pck_file_whole_gzip6_bytes"],
            "wasm_raw_bytes": report["initial_transfer"]["wasm_raw_bytes"],
            "wasm_gzip6_bytes": report["initial_transfer"]["wasm_gzip6_bytes"],
            "other_shell_gzip6_bytes": report["initial_transfer"]["other_shell_gzip6_bytes"],
            "total_initial_raw_bytes": report["initial_transfer"]["total_initial_raw_bytes"],
            "total_initial_gzip6_bytes": initial_gz,
            "total_initial_gzip6_mb": round(initial_gz / 1_000_000, 2),
            "crazygames_limit_mb": 50.0,
            "headroom_mb": round(50.0 - (initial_gz / 1_000_000), 2),
        },
        "top_15_entries": report["top_40_entries"][:15],
    }
    receipt_out.parent.mkdir(parents=True, exist_ok=True)
    receipt_out.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "build_id": build_id,
        "zip_path": str(zip_out),
        "zip_mb": round(zip_out.stat().st_size / 1_000_000, 2),
        "total_initial_gzip6_mb": receipt["sizes"]["total_initial_gzip6_mb"],
        "pck_gzip6_mb": round(receipt["sizes"]["pck_gzip6_bytes"] / 1_000_000, 2),
        "duplicate_vram_pairs": receipt["duplicate_vram_pairs"],
    }, indent=2))
    return receipt


def main() -> None:
    import runpy as _batch_runpy

    _batch_runpy.run_path(str(ROOT / "tools/storage/build_batch.py"))["guarded_cli"]()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path, help="Isolated batch output directory inside build/")
    parser.add_argument("--godot", default="/Applications/Godot.app/Contents/MacOS/Godot")
    parser.add_argument("--zip-out", type=Path, default=DEFAULT_ZIP)
    parser.add_argument("--receipt-out", type=Path, default=DEFAULT_RECEIPT)
    args = parser.parse_args()
    _batch_runpy.run_path(str(ROOT / "tools/storage/build_batch.py"))["guarded_cli"](args.out, "web")
    build_crazygames(
        args.out.resolve(),
        args.godot,
        args.zip_out.resolve(),
        args.receipt_out.resolve(),
    )


if __name__ == "__main__":
    main()
