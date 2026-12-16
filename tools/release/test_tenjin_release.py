"""Public-key isolation, native export configuration and final artifact checks."""
import hashlib
from io import BytesIO
import json
from pathlib import Path
import plistlib
import struct
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

import native_release as native
import tenjin_release as sdk
import verify_ios_artifact as apple


class InstallMeasurementTests(unittest.TestCase):
    def setUp(self):
        context = tempfile.TemporaryDirectory()
        self.addCleanup(context.cleanup)
        self.root = Path(context.name).resolve()
        self.source = self.root / "source"
        self.source.mkdir()
        self.source_settings = '[application]\nconfig/name="Waddle Wars"\n[analytics]\nnative_enabled=true\n'
        (self.source / "project.godot").write_text(self.source_settings)
        self.inputs = self.root / "inputs"
        self.inputs.mkdir()
        self.keys = {"ios": "ApplePublicKeyFixture", "android": "GooglePublicKeyFixture"}
        self.write_keys(self.keys)
        self.archive = self.inputs / sdk.ZIP_NAME
        with ZipFile(self.archive, "w") as package:
            package.writestr("addons/tenjin/plugin.cfg", "fixture plugin")
            package.writestr("addons/tenjin/tenjin.gd", "fixture script")
            package.writestr("addons/tenjin/tenjin.gdextension", b"fixture descriptor")
            for platform in ("ios", "macos", "android", "linux"):
                package.writestr(f"addons/tenjin/bin/{platform}/fixture", platform)
        self.digest = native.sha256(self.archive)
        self.enterContext(patch.object(sdk, "ZIP_SIZE", self.archive.stat().st_size))
        self.enterContext(patch.object(sdk, "ZIP_SHA256", self.digest))
        self.enterContext(patch.object(sdk, "IOS_BRIDGE_DESCRIPTOR_SHA256",
                                      hashlib.sha256(b"fixture descriptor").hexdigest()))
        self.enterContext(patch.object(native, "release_art_exclusion_paths", return_value=()))

    def write_keys(self, data):
        (self.inputs / "tenjin-app-keys.json").write_text(json.dumps(data))

    def prepare(self, platform, name, environment="production", enabled=True):
        return native.prepare(self.source, self.root / name, native.read_config(), platform, "1.3.0", 77,
                              "ABCDE12345" if platform == "ios" else "", None,
                              leaderboard_environment=environment, tenjin_inputs=self.inputs if enabled else None)

    def test_two_native_entry_points_freeze_only_the_corresponding_sdk_and_public_key(self):
        for platform in ("android", "ios"):
            with self.subTest(platform=platform):
                receipt = self.prepare(platform, platform)
                project = self.root / platform / "project"
                frozen = (project / "project.godot").read_text()
                self.assertEqual({p.name for p in (project / "addons/tenjin/bin").iterdir()},
                                 {"ios", "macos"} if platform == "ios" else {"android"})
                self.assertEqual((project / "addons/tenjin/tenjin.gdextension").exists(), platform == "ios")
                self.assertIn(self.keys[platform], frozen)
                self.assertNotIn(self.keys["android" if platform == "ios" else "ios"], frozen)
                self.assertTrue(all(key not in json.dumps(receipt) for key in self.keys.values()))
                self.assertEqual(native.verify_leaderboard_environment_binding(project, receipt), "production")
                self.assertTrue(native.verify_native_analytics_binding(project, receipt))
                if platform == "ios":
                    self.assertIn(sdk.ATT_DESCRIPTION, frozen)
                    self.assertIs(receipt["tenjin_release"]["native_measurement_dialog"], True)
                    uid = "addons/tenjin/tenjin.gdextension.uid"
                    self.assertEqual((project / uid).read_bytes(), sdk.IOS_BRIDGE_UID)
                    self.assertEqual(receipt["prepared_files"][uid], hashlib.sha256(sdk.IOS_BRIDGE_UID).hexdigest())
                    self.assertIn('privacy/tracking_domains=PackedStringArray("track.tenjin.com")',
                                  (project / "export_presets.cfg").read_text())
                (project / "project.godot").write_text(frozen.replace(self.keys[platform], "DifferentPublicKey"))
                with self.assertRaisesRegex(ValueError, "public SDK key"):
                    sdk.verify_settings(project, receipt)
        self.assertEqual((self.source / "project.godot").read_text(), self.source_settings)

    def test_ios_dialog_must_be_linked_and_match_its_release_purpose(self):
        receipt = {"native_measurement_dialog": True}
        symbols = {b"show_measurement_dialog", b"presentFrom:title:message:buttons:completion:"}
        sdk.verify_ios_dialog(receipt, sdk.ATT_DESCRIPTION, symbols)
        for symbol in symbols:
            with self.assertRaises(ValueError):
                sdk.verify_ios_dialog(receipt, sdk.ATT_DESCRIPTION, symbols - {symbol})
        with self.assertRaises(ValueError):
            sdk.verify_ios_dialog(receipt, sdk._ORIGINAL_ATT_DESCRIPTION, symbols)
        sdk.verify_ios_dialog({}, sdk._ORIGINAL_ATT_DESCRIPTION, set())
        with self.assertRaises(ValueError):
            sdk.verify_ios_dialog({}, sdk.ATT_DESCRIPTION, symbols)

    def test_optional_and_staging_fail_closed(self):
        receipt = self.prepare("android", "ordinary", enabled=False)
        self.assertNotIn("tenjin_release", receipt)
        self.assertFalse((self.root / "ordinary/project/addons/tenjin").exists())
        with self.assertRaisesRegex(ValueError, "production|store releases"):
            self.prepare("android", "wrong-channel", environment="staging")
        with patch.object(sdk, "ZIP_SHA256", "0" * 64), self.assertRaisesRegex(ValueError, "checksum"):
            self.prepare("android", "tampered")

    def test_rejects_foreign_package_ambiguous_inputs_and_server_key(self):
        with self.assertRaises(ValueError):
            sdk.public_key(self.inputs, "ios", "com.example.other")
        for fields in ({"ios": "sk-secretserverkey", "android": self.keys["android"]},
                       {**self.keys, "callback_key": "fake-token"}, {k: "SamePublicFixture" for k in self.keys}):
            self.write_keys(fields)
            with self.assertRaises(ValueError):
                sdk.public_key(self.inputs, "ios", native.read_config()["bundle_id"])

    def test_network_fetch_verifies_and_discards_temp_archive(self):
        content = self.archive.read_bytes()
        self.archive.unlink()
        with patch.object(sdk, "urlopen", return_value=BytesIO(content)) as fetch:
            self.prepare("android", "download")
            fetch.assert_called_once_with(sdk.ZIP_URL, timeout=60)
        self.assertEqual(list(self.inputs.iterdir()), [self.inputs / "tenjin-app-keys.json"])
        with patch.object(sdk, "urlopen", return_value=BytesIO(content + b"bad")), self.assertRaisesRegex(ValueError, "Oversize"):
            self.prepare("ios", "oversize")

    def test_signed_android_bundle_requires_bridge_referrer_registration_and_permission(self):
        aab = self.root / "fixture.aab"
        registration = '<manifest xmlns:android="http://schemas.android.com/apk/res/android"><uses-permission android:name="com.google.android.gms.permission.AD_ID"/><application><meta-data android:name="org.godotengine.plugin.v2.TenjinSDK" android:value="com.tenjin.godot.TenjinGodotPlugin"/></application></manifest>'
        bridge = b"Lcom/tenjin/godot/TenjinGodotPlugin;Lcom/tenjin/android/TenjinSDK;"
        referrer = b"Lcom/android/installreferrer/api/InstallReferrerClient;"
        with ZipFile(aab, "w") as bundle:
            bundle.writestr("base/dex/classes.dex", bridge)
            bundle.writestr("base/dex/classes2.dex", referrer)
        sdk.check_android_plugin(registration, aab)
        with ZipFile(aab, "a") as bundle:
            bundle.writestr("assetPackInstallTime/assets/.godot/extension_list.cfg",
                            "res://addons/tenjin/tenjin.gdextension\n")
        with self.assertRaisesRegex(ValueError, "extension registration"):
            sdk.check_android_plugin(registration, aab)
        with self.assertRaisesRegex(ValueError, "manifest"):
            sdk.check_android_plugin(registration.replace("AD_ID", "OTHER"), aab)
        with ZipFile(aab, "w") as bundle:
            bundle.writestr("base/dex/classes.dex", bridge)
            bundle.writestr("assets/fake.dex", referrer)
        with self.assertRaisesRegex(ValueError, "referrer"):
            sdk.check_android_plugin(registration, aab)

    def test_android_resolved_sdk_pin(self):
        aar = self.root / "caches/modules-2/files-2.1/com.tenjin/android-sdk/2.0.1/cache/android-sdk-2.0.1.aar"
        with self.assertRaisesRegex(ValueError, "missing"):
            sdk.verify_android_dependency(self.root)
        aar.parent.mkdir(parents=True)
        aar.write_bytes(b"reviewed AAR fixture")
        with patch.object(sdk, "ANDROID_AAR_SHA256", native.sha256(aar)):
            self.assertEqual(sdk.verify_android_dependency(self.root), native.sha256(aar))
            aar.write_bytes(b"unreviewed AAR fixture")
            with self.assertRaisesRegex(ValueError, "checksum"):
                sdk.verify_android_dependency(self.root)

    def test_optional_vendor_types_do_not_permit_billing_classes_calls_or_other_clients(self):
        import tenjin_android_billing as guard
        from verify_android_release import BILLING_DEX_CLASS_MARKERS
        vendor = "Class descriptor  : 'Lcom/tenjin/android/TenjinSDK;'"
        owner = "Class descriptor  : 'Lcom/example/Unexpected;'"
        name = "name          : 'goShopping'"
        guard.audit_disassembly([vendor, "type: 'Lcom/android/billingclient/api/Purchase;'"], BILLING_DEX_CLASS_MARKERS, 1)
        for lines in (
            ["Class descriptor  : 'Lcom/android/billingclient/api/Purchase;'"],
            [owner, "type: 'Lcom/android/billingclient/api/Purchase;'"],
            [vendor, "type: 'Lcom/android/billingclient/api/NewProduct;'"],
            [owner, name, "invoke-virtual {}, Lcom/tenjin/android/TenjinSDK;.enableAutoPurchaseTracking:()V"],
            [owner, name, "invoke-virtual {}, Lcom/tenjin/godot/TenjinGodotPlugin;.transaction:()V"],
            [owner, 'const-string "com.android.billingclient.api.Purchase"'],
        ):
            with self.subTest(lines=lines), self.assertRaises(ValueError):
                guard.audit_disassembly(lines, BILLING_DEX_CLASS_MARKERS, 1)
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            guard.audit_disassembly([owner], BILLING_DEX_CLASS_MARKERS, 2)

    def test_exact_ios_app_disclosures_for_attribution(self):
        types = {**apple.IOS_ANALYTICS_DATA_TYPES, "advertising_data": sdk.APPLE_ADVERTISING_DATA}
        entries = []
        for name, value in types.items():
            tracked = name in sdk.TRACKED_CATEGORIES
            purposes = ["NSPrivacyCollectedDataTypePurposeAnalytics"]
            if tracked:
                purposes.append("NSPrivacyCollectedDataTypePurposeDeveloperAdvertising")
            entries.append({"NSPrivacyCollectedDataType": value, "NSPrivacyCollectedDataTypeLinked": True,
                            "NSPrivacyCollectedDataTypeTracking": tracked, "NSPrivacyCollectedDataTypePurposes": purposes})
        manifest = {"NSPrivacyTracking": True, "NSPrivacyTrackingDomains": ["track.tenjin.com"], "NSPrivacyCollectedDataTypes": entries}
        path = self.root / "PrivacyInfo.xcprivacy"
        path.write_bytes(plistlib.dumps(manifest))
        self.assertEqual(apple._analytics_manifest(path, True), hashlib.sha256(path.read_bytes()).hexdigest())
        with self.assertRaises(ValueError):
            apple._analytics_manifest(path, False)
        manifest["NSPrivacyTrackingDomains"] = ["unreviewed.example"]
        path.write_bytes(plistlib.dumps(manifest))
        with self.assertRaises(ValueError):
            apple._analytics_manifest(path, True)

    def test_ios_framework_resigning_changes_only_signature_bytes(self):
        binary = self.root / "TenjinSDK"
        def signed_library(payload, signature):
            header = struct.pack("<8I", 0xFEEDFACF, 0x0100000C, 0, 6, 1, 16, 0, 0)
            return header + struct.pack("<4I", 0x1D, 16, 48 + len(payload), len(signature)) + payload + signature
        binary.write_bytes(signed_library(b"actual-code", b"archive-signature"))
        original = apple.code_without_signature(binary, dylib=True)
        with self.assertRaises(ValueError):
            apple.code_without_signature(binary)
        binary.write_bytes(signed_library(b"actual-code", b"export-signature-is-different"))
        self.assertEqual(original, apple.code_without_signature(binary, dylib=True))
        binary.write_bytes(signed_library(b"alteredcode", b"export-signature-is-different"))
        self.assertNotEqual(original, apple.code_without_signature(binary, dylib=True))
