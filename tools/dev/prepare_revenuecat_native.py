#!/usr/bin/env python3
"""Prepare a copied native Test Store project; never build, sign, install or publish.

Only generated debug candidates may use this context. No API key/session token
is copied into the project: the loopback-only server provides temporary identity.
Compiled plugin input must already exist; no production plugin is overwritten.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[2]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", choices=("ios", "android"), required=True)
    parser.add_argument("--plugin", type=Path, required=True, help="Prepared platform plugin directory, containing both debug/release artifacts")
    parser.add_argument("--api-base", default="http://127.0.0.1:54620")
    parser.add_argument("--account", choices=("A", "B"), default="A")
    parser.add_argument("--ios-team", default="", help="Existing public 10-character team ID; no signing/provisioning performed")
    parser.add_argument("--ios-simulator-profile", choices=("software-gl", "software-raster"),
                        help="Explicit Simulator Debug accommodation: software-raster reduces the whole render target with normal deadlines; legacy software-gl uses half-resolution 3D and a 300s loader")
    parser.add_argument("--ios-simulator-raster-scale", type=float, choices=(0.25, 0.5),
                        help="Whole-target raster scale for software-raster only (default: 0.25); logical layout/input stay unchanged")
    parser.add_argument("destination", type=Path)
    args = parser.parse_args(argv)
    if args.ios_simulator_profile and args.platform != "ios":
        parser.error("--ios-simulator-profile is iOS-only")
    if args.ios_simulator_raster_scale is not None and args.ios_simulator_profile != "software-raster":
        parser.error("--ios-simulator-raster-scale requires --ios-simulator-profile software-raster")
    raster_scale = args.ios_simulator_raster_scale if args.ios_simulator_raster_scale is not None else 0.25
    destination, plugin = args.destination.resolve(), args.plugin.resolve()
    if destination.exists():
        parser.error("destination must be new")
    if destination.is_relative_to(ROOT) and not any(destination.is_relative_to(ROOT / name) for name in ("build", "qa_shots")):
        parser.error("in-repository output must stay in ignored build or qa_shots storage")
    url = urlsplit(args.api_base)
    expected = "10.0.2.2" if args.platform == "android" else "127.0.0.1"
    if (url.scheme != "http" or url.hostname != expected or url.path or url.query or url.fragment
            or url.username or url.password or not url.port or not 1024 <= url.port <= 65535):
        parser.error("API base must be the exact local simulator host and explicit unprivileged port")
    required = (["WaddleRevenueCat.gdip", "WaddleRevenueCat.debug.a", "WaddleRevenueCat.release.a", "RevenueCat_RevenueCat.bundle"]
                if args.platform == "ios" else ["plugin.cfg", "export_plugin.gd", "bin/debug/WaddleRevenueCat-debug.aar", "bin/release/WaddleRevenueCat-release.aar"])
    if any(not (plugin / name).exists() for name in required):
        parser.error("compiled plugin is incomplete; both matching debug/release artifacts and SDK resources are required")
    if args.platform == "ios" and not re.fullmatch(r"[A-Z0-9]{10}", args.ios_team):
        parser.error("iOS preparation requires the existing public Apple team ID")
    if '[commerce]' in (ROOT / 'project.godot').read_text():
        parser.error("source already contains commerce configuration; review it before preparing a separate test candidate")
    if args.ios_simulator_profile:
        source_project = (ROOT / "project.godot").read_text()
        if (source_project.count('SceneRouter="*res://scripts/utilities/scene_router.gd"') != 1
                or source_project.count('SettingsManager="*res://scripts/save/settings_manager.gd"') != 1
                or source_project.count('[autoload]\n') != 1
                or source_project.count('[application]\n') != 1
                or re.search(r'^config/(?:use_custom_user_dir|custom_user_dir_name)=', source_project, re.M)
                or '[qa]' in source_project):
            parser.error("simulator profile requires unambiguous production router and isolated test-save configuration")
        if args.ios_simulator_profile == "software-raster":
            if (source_project.count('window/stretch/mode="canvas_items"') != 1
                    or source_project.count('window/stretch/aspect="expand"') != 1
                    or source_project.count('[rendering]\n') > 1
                    or len(re.findall(r'^renderer/rendering_method\.ios=', source_project, re.M)) > 1):
                parser.error("software-raster requires canvas_items/expand and unambiguous rendering configuration")
    destination.mkdir(parents=True)
    for name in ("assets", "data", "scenes", "scripts", "shaders", "addons", "ios"):
        source = ROOT / name
        if not source.exists():
            continue
        if sys.platform == "darwin":
            subprocess.run(["cp", "-cR", str(source), str(destination / name)], check=True)
        else:
            shutil.copytree(source, destination / name)
    dev = destination / "_dev_revenuecat"
    dev.mkdir()
    shutil.copy2(ROOT / "tools/dev/revenuecat_native_context.gd", dev / "context.gd")
    project = (ROOT / "project.godot").read_text()
    project = project.replace('[application]\n', '[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="waddle-wars-revenuecat-native-local"\n', 1)
    project = project.replace('CommerceClient="*res://scripts/commerce/commerce_client.gd"', 'CommerceClient="*res://_dev_revenuecat/context.gd"')
    project += '\n[commerce]\nprovider="revenuecat"\nrevenuecat_test_mode=true\n'
    project += 'revenuecat_test_api=' + json.dumps(args.api_base) + '\nrevenuecat_test_account=' + json.dumps(args.account) + '\n'
    profile_files = {}
    if args.ios_simulator_profile == "software-gl":
        # Keep the native-tested render helper byte-for-byte; the copied project
        # enforces its save isolation and the router independently guards it.
        if ('config/use_custom_user_dir=true\n' not in project
                or 'config/custom_user_dir_name="waddle-wars-revenuecat-native-local"\n' not in project):
            parser.error("simulator profile requires the isolated custom test save")
        for name in ("ios_simulator_half_resolution.gd", "ios_simulator_scene_router.gd"):
            shutil.copy2(ROOT / "tools/dev" / name, dev / name)
            profile_files[name] = hashlib.sha256((dev / name).read_bytes()).hexdigest()
        project = project.replace('SceneRouter="*res://scripts/utilities/scene_router.gd"',
                                  'SceneRouter="*res://_dev_revenuecat/ios_simulator_scene_router.gd"')
        settings_autoload = 'SettingsManager="*res://scripts/save/settings_manager.gd"\n'
        project = project.replace(settings_autoload, settings_autoload + 'IOSSimulatorRenderProfile="*res://_dev_revenuecat/ios_simulator_half_resolution.gd"\n', 1)
        project += '\n[qa]\nios_simulator_render_profile="ios-simulator-half-resolution-3d"\nios_simulator_loading_profile="ios-simulator-software-gl-300s"\n'
    elif args.ios_simulator_profile == "software-raster":
        name = "ios_simulator_raster_profile.gd"
        shutil.copy2(ROOT / "tools/dev" / name, dev / name)
        profile_files[name] = hashlib.sha256((dev / name).read_bytes()).hexdigest()
        settings_autoload = 'SettingsManager="*res://scripts/save/settings_manager.gd"\n'
        project = project.replace(settings_autoload, settings_autoload
                                  + 'IOSSimulatorRasterProfile="*res://_dev_revenuecat/ios_simulator_raster_profile.gd"\n', 1)
        renderer = 'renderer/rendering_method.ios="gl_compatibility"'
        if re.search(r'^renderer/rendering_method\.ios=', project, re.M):
            project = re.sub(r'^renderer/rendering_method\.ios=.*$', renderer, project, flags=re.M)
        elif '[rendering]\n' in project:
            project = project.replace('[rendering]\n', '[rendering]\n' + renderer + '\n', 1)
        else:
            project += '\n[rendering]\n' + renderer + '\n'
        project += '\n[qa]\nios_simulator_render_profile="ios-simulator-software-raster"\n'
        project += 'ios_simulator_raster_scale=' + str(raster_scale) + '\n'
    addon = 'res://addons/WaddleRevenueCat/plugin.cfg'
    if args.platform == "android":
        project = project.replace('"res://addons/GodotGooglePlayBilling/plugin.cfg"', json.dumps(addon))
        if addon not in project:
            if '[editor_plugins]' not in project:
                project += '\n[editor_plugins]\nenabled=PackedStringArray(' + json.dumps(addon) + ')\n'
            else:
                parser.error("copy contains an unexpected editor plugin configuration")
        shutil.copytree(plugin, destination / "addons/WaddleRevenueCat")
    else:
        shutil.copytree(plugin, destination / "ios/plugins/WaddleRevenueCat")
    (destination / "project.godot").write_text(project)
    presets = (ROOT / "export_presets.cfg").read_text()
    blocks = re.split(r'(?=^\[preset\.\d+\]$)', presets, flags=re.M)
    selected = []
    for block in blocks:
        platform = 'iOS' if args.platform == 'ios' else 'Android'
        if 'platform="' + platform + '"' not in block:
            continue
        block = re.sub(r'\[preset\.\d+', '[preset.0', block)
        block = re.sub(r'^custom_features=.*$', 'custom_features="native_accounts,native_commerce"', block, flags=re.M)
        if 'custom_features=' not in block:
            block = block.replace('[preset.0]\n', '[preset.0]\ncustom_features="native_accounts,native_commerce"\n', 1)
        if args.platform == 'android':
            block = re.sub(r'^package/unique_name=.*$', 'package/unique_name="com.blubberandbyte.waddlewars.revenuecatdev"', block, flags=re.M)
            block += '\ngradle_build/use_gradle_build=true\npermissions/internet=true\n'
        selected.append(block)
    if args.platform == 'ios' and not selected:
        # Main source has no iOS preset. Generate only this isolated, project-only
        # debug preparation; never copy signing profiles or release credentials.
        selected = ['''[preset.0]
name="iOS RevenueCat Local Test"
platform="iOS"
runnable=true
advanced_options=true
custom_features="native_accounts,native_commerce"
export_filter="all_resources"
include_filter="data/wardrobe/*.json,data/commerce/*.json"
exclude_filter="tests/*,qa_shots/*,art_src/*"
export_path="build/revenuecat-test.zip"
script_export_mode=2

[preset.0.options]
application/app_store_team_id=''' + json.dumps(args.ios_team) + '''
application/bundle_identifier="com.blubberandbyte.waddlewars.revenuecatdev"
application/short_version="1.0.0"
application/version="1"
application/min_ios_version="15.0"
application/export_project_only=true
architectures/arm64=true
plugins/WaddleRevenueCat=true
plugins/WaddleStoreKit=true
''']
    if len(selected) != 1:
        parser.error("expected one platform export preset in source")
    (destination / "export_presets.cfg").write_text(selected[0])
    receipt = {"state": "prepared_unbuilt", "platform": args.platform, "debug_only": True,
               "provider": "revenuecat", "account": args.account, "api_base": args.api_base,
               "credentials_embedded": False, "native_purchase_verified": False,
               "store_ready": False,
               "remaining": ["match every native plugin/engine architecture, including preserved WaddleStoreKit auth plugin", "permit local networking only in this debug candidate",
                             "export and link debug app", "run actual native Test Store UI and server readback acceptance"]}
    if args.ios_simulator_profile == "software-gl":
        receipt["ios_simulator_profile"] = {
            "name": args.ios_simulator_profile, "scale_3d": 0.5, "ui_scale_changed": False,
            "loading_no_progress_msec": 30000, "loading_max_total_msec": 300000,
            "default_loading_max_total_msec": 120000, "loading_scope": "covered_waddle_run_only",
            "helpers_sha256": profile_files, "physical_device_graphics_or_performance_acceptance": False,
            "native_profile_verified": False,
        }
    elif args.ios_simulator_profile == "software-raster":
        receipt["ios_simulator_profile"] = {
            "name": args.ios_simulator_profile, "raster_scale": raster_scale,
            "raster_scope": "whole_root_viewport_2d_and_3d", "render_target_resolution_changed": True,
            "logical_layout_or_input_override": False, "scale_3d_override": False,
            "forced_standard_settings": {"display/shadow_quality": "off", "display/msaa": "off"},
            "settings_persistence": "isolated_test_save_only",
            "visual_limitations": ["reduced raster sharpness", "dynamic shadows disabled", "MSAA disabled"],
            "renderer": "gl_compatibility", "loading_no_progress_msec": 30000,
            "loading_max_total_msec": 120000, "production_router_unchanged": True,
            "helpers_sha256": profile_files, "physical_device_graphics_or_performance_acceptance": False,
            "native_profile_verified": False,
        }
    (destination / "revenuecat-test-candidate.json").write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps(receipt, indent=2))


if __name__ == '__main__':
    main()
