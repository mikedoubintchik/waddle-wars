import contextlib
import hashlib
import io
import json
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch

import prepare_revenuecat_native as prepare


class NativePreparationTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / "source"
        self.root.mkdir()
        self.source_project = ('[application]\nconfig/name="Fixture"\n[autoload]\n'
                               'SettingsManager="*res://scripts/save/settings_manager.gd"\n'
                               'SceneRouter="*res://scripts/utilities/scene_router.gd"\n'
                               'CommerceClient="*res://scripts/commerce/commerce_client.gd"\n')
        (self.root / "project.godot").write_text(self.source_project)
        (self.root / "export_presets.cfg").write_text('[preset.0]\nplatform="Android"\n[preset.0.options]\npackage/unique_name="fixture"\n')
        dev = self.root / "tools/dev"
        dev.mkdir(parents=True)
        for name in ("revenuecat_native_context.gd", "ios_simulator_half_resolution.gd",
                     "ios_simulator_scene_router.gd", "ios_simulator_raster_profile.gd"):
            shutil.copy2(prepare.ROOT / "tools/dev" / name, dev / name)
        self.plugin = Path(self.temp.name) / "plugin"
        self.plugin.mkdir()
        for name in ("WaddleRevenueCat.gdip", "WaddleRevenueCat.debug.a", "WaddleRevenueCat.release.a",
                     "RevenueCat_RevenueCat.bundle", "plugin.cfg", "export_plugin.gd",
                     "bin/debug/WaddleRevenueCat-debug.aar", "bin/release/WaddleRevenueCat-release.aar"):
            target = self.plugin / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(b"fixture")
        self.destination = Path(self.temp.name) / "candidate"

    def run_prepare(self, platform="ios", extra=()):
        host = "10.0.2.2" if platform == "android" else "127.0.0.1"
        args = ["--platform", platform, "--plugin", str(self.plugin), "--api-base", f"http://{host}:54620",
                "--ios-team", "ABCDEFGHIJ", *extra, str(self.destination)]
        with patch.object(prepare, "ROOT", self.root), contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            prepare.main(args)
        return json.loads((self.destination / "revenuecat-test-candidate.json").read_text())

    def test_default_platforms_retain_production_router_and_no_profile(self):
        for platform in ("ios", "android"):
            with self.subTest(platform=platform):
                self.destination = Path(self.temp.name) / platform
                receipt = self.run_prepare(platform)
                project = (self.destination / "project.godot").read_text()
                self.assertIn('SceneRouter="*res://scripts/utilities/scene_router.gd"', project)
                self.assertNotIn("IOSSimulator", project)
                self.assertNotIn("[qa]", project)
                self.assertNotIn("ios_simulator_profile", receipt)
                self.assertEqual([p.name for p in (self.destination / "_dev_revenuecat").iterdir()], ["context.gd"])
                expected = self.source_project.replace('[application]\n', '[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="waddle-wars-revenuecat-native-local"\n', 1)
                expected = expected.replace('CommerceClient="*res://scripts/commerce/commerce_client.gd"', 'CommerceClient="*res://_dev_revenuecat/context.gd"')
                expected += '\n[commerce]\nprovider="revenuecat"\nrevenuecat_test_mode=true\nrevenuecat_test_api="http://' + ("10.0.2.2" if platform == "android" else "127.0.0.1") + ':54620"\nrevenuecat_test_account="A"\n'
                if platform == "android":
                    expected += '\n[editor_plugins]\nenabled=PackedStringArray("res://addons/WaddleRevenueCat/plugin.cfg")\n'
                self.assertEqual(project, expected)

    def test_ios_profile_copies_exact_helpers_and_declares_limits(self):
        receipt = self.run_prepare(extra=("--ios-simulator-profile", "software-gl"))
        project = (self.destination / "project.godot").read_text()
        self.assertIn('config/use_custom_user_dir=true\n', project)
        self.assertIn('config/custom_user_dir_name="waddle-wars-revenuecat-native-local"\n', project)
        self.assertIn('SceneRouter="*res://_dev_revenuecat/ios_simulator_scene_router.gd"', project)
        self.assertIn('SettingsManager="*res://scripts/save/settings_manager.gd"\nIOSSimulatorRenderProfile=', project)
        self.assertIn('ios_simulator_render_profile="ios-simulator-half-resolution-3d"', project)
        self.assertIn('ios_simulator_loading_profile="ios-simulator-software-gl-300s"', project)
        profile = receipt["ios_simulator_profile"]
        self.assertEqual((profile["scale_3d"], profile["loading_no_progress_msec"], profile["loading_max_total_msec"], profile["default_loading_max_total_msec"]), (0.5, 30000, 300000, 120000))
        self.assertFalse(profile["native_profile_verified"])
        self.assertEqual(profile["loading_scope"], "covered_waddle_run_only")
        self.assertFalse(profile["physical_device_graphics_or_performance_acceptance"])
        for name, sha in profile["helpers_sha256"].items():
            copied = (self.destination / "_dev_revenuecat" / name).read_bytes()
            self.assertEqual(copied, (self.root / "tools/dev" / name).read_bytes())
            self.assertEqual(hashlib.sha256(copied).hexdigest(), sha)
        self.assertEqual(profile["helpers_sha256"]["ios_simulator_half_resolution.gd"], "761d65ffef16918f7b25b2522ec9cbc4c2d8786a6be8b8fa112b0689bdb3d096")

    def test_android_opt_in_fails_before_writing(self):
        with self.assertRaises(SystemExit):
            self.run_prepare("android", ("--ios-simulator-profile", "software-gl"))
        self.assertFalse(self.destination.exists())

    def test_invalid_profile_or_ambiguous_save_fails_before_writing(self):
        with self.assertRaises(SystemExit):
            self.run_prepare(extra=("--ios-simulator-profile", "unbounded"))
        self.assertFalse(self.destination.exists())
        (self.root / "project.godot").write_text(self.source_project.replace('[application]\n', '[application]\nconfig/use_custom_user_dir=false\n'))
        with self.assertRaises(SystemExit):
            self.run_prepare(extra=("--ios-simulator-profile", "software-gl"))
        self.assertFalse(self.destination.exists())

    def raster_source(self, rendering='[rendering]\nrenderer/rendering_method="mobile"\n'):
        project = self.source_project + ('\n[display]\nwindow/stretch/mode="canvas_items"\n'
                                         'window/stretch/aspect="expand"\n') + rendering
        (self.root / "project.godot").write_text(project)
        return project

    def test_raster_profile_preserves_router_quality_and_source(self):
        source = self.raster_source()
        receipt = self.run_prepare(extra=("--ios-simulator-profile", "software-raster"))
        project = (self.destination / "project.godot").read_text()
        self.assertEqual((self.root / "project.godot").read_text(), source)
        self.assertIn('SceneRouter="*res://scripts/utilities/scene_router.gd"', project)
        self.assertIn('SettingsManager="*res://scripts/save/settings_manager.gd"\nIOSSimulatorRasterProfile=', project)
        self.assertIn('ios_simulator_render_profile="ios-simulator-software-raster"', project)
        self.assertIn('ios_simulator_raster_scale=0.25', project)
        self.assertIn('renderer/rendering_method="mobile"', project)
        self.assertIn('renderer/rendering_method.ios="gl_compatibility"', project)
        self.assertNotIn("ios_simulator_loading_profile", project)
        self.assertNotIn("ios_simulator_scene_router", project)
        self.assertNotIn("scaling_3d", project)
        self.assertNotIn("msaa", project)
        self.assertNotIn("shadow", project)
        self.assertEqual(sorted(p.name for p in (self.destination / "_dev_revenuecat").iterdir()),
                         ["context.gd", "ios_simulator_raster_profile.gd"])
        profile = receipt["ios_simulator_profile"]
        self.assertEqual(profile["raster_scale"], 0.25)
        self.assertEqual((profile["loading_no_progress_msec"], profile["loading_max_total_msec"]), (30000, 120000))
        self.assertTrue(profile["production_router_unchanged"])
        self.assertTrue(profile["render_target_resolution_changed"])
        self.assertFalse(profile["logical_layout_or_input_override"])
        self.assertFalse(profile["scale_3d_override"])
        self.assertEqual(profile["forced_standard_settings"],
                         {"display/shadow_quality": "off", "display/msaa": "off"})
        self.assertEqual(profile["settings_persistence"], "isolated_test_save_only")
        self.assertFalse(profile["native_profile_verified"])
        self.assertFalse(profile["physical_device_graphics_or_performance_acceptance"])
        helper = (self.destination / "_dev_revenuecat/ios_simulator_raster_profile.gd").read_bytes()
        self.assertEqual(helper, (self.root / "tools/dev/ios_simulator_raster_profile.gd").read_bytes())
        self.assertEqual(profile["helpers_sha256"], {"ios_simulator_raster_profile.gd": hashlib.sha256(helper).hexdigest()})

    def test_raster_half_and_existing_ios_renderer_override(self):
        self.raster_source('[rendering]\nrenderer/rendering_method="mobile"\nrenderer/rendering_method.ios="mobile"\n')
        receipt = self.run_prepare(extra=("--ios-simulator-profile", "software-raster", "--ios-simulator-raster-scale", "0.5"))
        project = (self.destination / "project.godot").read_text()
        self.assertEqual(project.count('renderer/rendering_method.ios='), 1)
        self.assertIn('renderer/rendering_method.ios="gl_compatibility"', project)
        self.assertIn('ios_simulator_raster_scale=0.5', project)
        self.assertEqual(receipt["ios_simulator_profile"]["raster_scale"], 0.5)

    def test_raster_missing_rendering_section_is_added_once(self):
        self.raster_source("")
        self.run_prepare(extra=("--ios-simulator-profile", "software-raster"))
        project = (self.destination / "project.godot").read_text()
        self.assertEqual(project.count('[rendering]\n'), 1)
        self.assertEqual(project.count('renderer/rendering_method.ios='), 1)

    def test_raster_rejects_wrong_platform_scale_and_layout_before_writes(self):
        valid_source = self.raster_source()
        for platform, extra in (
            ("android", ("--ios-simulator-profile", "software-raster")),
            ("ios", ("--ios-simulator-profile", "software-raster", "--ios-simulator-raster-scale", "0.3")),
            ("ios", ("--ios-simulator-raster-scale", "0.5")),
            ("ios", ("--ios-simulator-profile", "software-gl", "--ios-simulator-raster-scale", "0.5")),
        ):
            with self.subTest(platform=platform, extra=extra), self.assertRaises(SystemExit):
                self.run_prepare(platform, extra)
            self.assertFalse(self.destination.exists())
        for invalid in (
            valid_source.replace('mode="canvas_items"', 'mode="viewport"'),
            valid_source.replace('aspect="expand"', 'aspect="keep"'),
            valid_source + '\n[rendering]\n',
            valid_source + 'renderer/rendering_method.ios="mobile"\nrenderer/rendering_method.ios="gl_compatibility"\n',
        ):
            (self.root / "project.godot").write_text(invalid)
            with self.subTest(source=invalid), self.assertRaises(SystemExit):
                self.run_prepare(extra=("--ios-simulator-profile", "software-raster"))
            self.assertFalse(self.destination.exists())


if __name__ == "__main__":
    unittest.main()
