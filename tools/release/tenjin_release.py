"""Stage the official install-attribution plugin only in an explicitly selected native candidate."""
from __future__ import annotations

import hashlib
from contextlib import contextmanager
import json
from pathlib import Path
import re
import shutil
import stat
import tempfile
from urllib.request import urlopen
import xml.etree.ElementTree as ET
import zipfile

# Official release at https://github.com/tenjin/tenjin-godot-sdk/releases/tag/1.0.0
SDK_VERSION = "1.0.0"
ZIP_NAME = f"tenjin-godot-sdk-{SDK_VERSION}.zip"
ZIP_SHA256 = "a845ad7b7adeb6c0d481cc51d3983eec24212a20997a2d2088760b2be28ffe0b"
ZIP_SIZE = 58_726_792
ZIP_URL = f"https://github.com/tenjin/tenjin-godot-sdk/releases/download/{SDK_VERSION}/{ZIP_NAME}"
ANDROID_AAR_SHA256 = "daa6d503828b37849ab99d6b270913b7463b1a105cb31a1c43df79f117b16aaa"
TRACKING_DOMAIN = "track.tenjin.com"
ATT_DESCRIPTION = "Our analytics partner uses device IDs and app opens to see which ads lead to installs."
_ORIGINAL_ATT_DESCRIPTION = ("If you allow tracking, Tenjin receives your device identifier when you first open Waddle Wars "
                             "and when you return, including if you found the game without an ad. Tenjin reports installs "
                             "from eligible ChatGPT ads to OpenAI. You can play either way.")
IOS_SDK_MANIFEST_SHA256 = "938e0bd211fe6f2289fd07a62c5af614240042da1c5cea764c7974c0f97c73e7"
IOS_BRIDGE_DESCRIPTOR_SHA256 = "3574506f0662a249a193889e99c0cf55c32aa7034eeffe787bece1d06b8ff02f"
IOS_BRIDGE_UID = b"uid://4siiyfc0pg1d\n"
TRACKED_CATEGORIES = {"device_id", "advertising_data", "product_interaction"}
APPLE_ADVERTISING_DATA = "NSPrivacyCollectedDataTypeAdvertisingData"


def verify_ios_dialog(receipt, usage_description, binary_strings):
    if "native_measurement_dialog" not in receipt:  # Archived candidates before the native dialog.
        if usage_description != _ORIGINAL_ATT_DESCRIPTION:
            raise ValueError("Unexpected archived iOS tracking purpose")
        return
    if (receipt["native_measurement_dialog"] is not True or usage_description != ATT_DESCRIPTION
            or b"show_measurement_dialog" not in binary_strings
            or b"presentFrom:title:message:buttons:completion:" not in binary_strings):
        raise ValueError("Missing native install-measurement dialog or changed tracking purpose")


def public_key(directory, platform, bundle_id):
    config = directory / "tenjin-app-keys.json"
    if not config.is_file() or config.is_symlink() or config.stat().st_size > 2048:
        raise ValueError("Tenjin requires the platform's small public app config")
    data = json.loads(config.read_text())
    if (bundle_id != "com.blubberandbyte.waddlewars" or platform not in ("ios", "android")
            or not isinstance(data, dict) or set(data) != {"android", "ios"} or data["android"] == data["ios"]):
        raise ValueError("Tenjin requires separate Android and iOS public keys for the registered Waddle Wars app")
    key = data[platform]
    if (not isinstance(key, str) or not re.fullmatch(r"[A-Za-z0-9_-]{12,128}", key)
            or key.lower().startswith(("sk-", "sk_", "bearer", "test_", "your_", "replace", "placeholder"))):
        raise ValueError("Invalid Tenjin public app SDK key")
    return key


@contextmanager
def pinned_archive(directory, candidate):
    archive = directory / ZIP_NAME
    if archive.is_symlink():
        raise ValueError("Refusing a linked SDK ZIP")
    download = not archive.exists()
    if not download:
        if not archive.is_file() or archive.stat().st_size != ZIP_SIZE:
            raise ValueError("Unexpected size of pinned Tenjin SDK release ZIP")
        stream = archive.open("rb")
    else:
        # A gated preparation owns this transient download. The private key directory is read-only.
        stream = tempfile.TemporaryFile(dir=candidate)
    with stream:
        if download:
            with urlopen(ZIP_URL, timeout=60) as response:
                while chunk := response.read(1024 * 1024):
                    if stream.tell() + len(chunk) > ZIP_SIZE:
                        raise ValueError("Oversize Tenjin release ZIP")
                    stream.write(chunk)
            if stream.tell() != ZIP_SIZE:
                raise ValueError("Incomplete Tenjin release ZIP")
            stream.seek(0)
        if hashlib.file_digest(stream, "sha256").hexdigest() != ZIP_SHA256:
            raise ValueError("Official Tenjin SDK release ZIP checksum mismatch")
        stream.seek(0)
        yield stream


def stage_addon(directory, project, platform, bundle_id, environment):
    if (platform not in ("android", "ios") or environment != "production" or not directory.is_absolute()
            or directory.is_symlink() or not directory.is_dir() or (project / "addons/tenjin").exists()):
        raise ValueError("Tenjin requires isolated native production preparation and a separate input directory")
    key = public_key(directory, platform, bundle_id)
    native_bins = ("ios", "macos") if platform == "ios" else ("android",)
    with pinned_archive(directory, project.parent) as stream:
        with zipfile.ZipFile(stream) as package:
            for entry in package.infolist():
                path = Path(entry.filename)
                if (path.parts[:2] != ("addons", "tenjin") or ".." in path.parts
                        or stat.S_ISLNK(entry.external_attr >> 16)):
                    raise ValueError("Unexpected member in Tenjin release")
                if entry.is_dir():
                    continue
                # Android registers the native singleton through the AAR.
                # Scanning the iOS extension on Android leaves a broken entry
                # in the shipped Godot extension list even when the descriptor
                # itself is filtered by the official export plugin.
                if platform == "android" and path.name in ("tenjin.gdextension", "tenjin.gdextension.uid"):
                    continue
                if path.parts[2] == "bin" and path.parts[3] not in native_bins:
                    continue
                target = project / path
                target.parent.mkdir(parents=True, exist_ok=True)
                with package.open(entry) as source, target.open("xb") as destination:
                    shutil.copyfileobj(source, destination)
                target.chmod(0o755 if entry.external_attr >> 16 & 0o111 else 0o644)
    if platform == "ios":
        # Godot otherwise creates a random extension resource ID after the
        # release snapshot is frozen. Keep this app-owned sidecar in the
        # prepared inventory, alongside the unchanged official descriptor.
        descriptor = project / "addons/tenjin/tenjin.gdextension"
        if hashlib.sha256(descriptor.read_bytes()).hexdigest() != IOS_BRIDGE_DESCRIPTOR_SHA256:
            raise ValueError("Tenjin iOS bridge descriptor checksum mismatch")
        with descriptor.with_suffix(".gdextension.uid").open("xb") as output:
            output.write(IOS_BRIDGE_UID)
    return key


def verify_android_dependency(gradle_home):
    folder = gradle_home / "caches/modules-2/files-2.1/com.tenjin/android-sdk"
    candidates = list(folder.glob("*/*/*.aar"))
    if not candidates:
        raise ValueError("Resolved Tenjin Android SDK artifact missing from this build's Gradle cache")
    for candidate in candidates:
        if candidate.parent.parent.name != "2.0.1" or candidate.name != "android-sdk-2.0.1.aar" or candidate.is_symlink():
            raise ValueError("Unexpected Tenjin Android SDK artifact in isolated build")
        with candidate.open("rb") as stream:
            if hashlib.file_digest(stream, "sha256").hexdigest() != ANDROID_AAR_SHA256:
                raise ValueError("Resolved Tenjin Android SDK checksum mismatch")
    return ANDROID_AAR_SHA256


def check_android_plugin(validated_manifest, bundle):
    manifest = ET.fromstring(validated_manifest)
    android = "{http://schemas.android.com/apk/res/android}"
    registrations = [entry.get(android + "value") for entry in manifest.findall("application/meta-data")
                     if entry.get(android + "name") == "org.godotengine.plugin.v2.TenjinSDK"]
    permissions = {entry.get(android + "name") for entry in manifest.findall("uses-permission")}
    if any("com.android.vending.billing" in value.lower() or "com.android.billingclient" in value.lower()
           for node in manifest.iter() for value in node.attrib.values()):
        raise ValueError("Android attribution app declares billing support")
    if registrations != ["com.tenjin.godot.TenjinGodotPlugin"] or "com.google.android.gms.permission.AD_ID" not in permissions:
        raise ValueError("Final Android manifest lacks the reviewed Tenjin registration or advertising ID permission")
    missing = {b"Lcom/tenjin/godot/TenjinGodotPlugin;", b"Lcom/tenjin/android/TenjinSDK;",
               b"Lcom/android/installreferrer/api/InstallReferrerClient;"}
    overlap = max(map(len, missing)) - 1
    with zipfile.ZipFile(bundle) as archive:
        for name in archive.namelist():
            if name.endswith("/assets/.godot/extension_list.cfg"):
                entry = archive.getinfo(name)
                if entry.file_size > 128 * 1024 or b"res://addons/tenjin/tenjin.gdextension" in archive.read(entry):
                    raise ValueError("Android must use the Tenjin AAR without a desktop or iOS extension registration")
            if not re.fullmatch(r"base/dex/classes[0-9]*\.dex", name):
                continue
            tail = b""
            with archive.open(name) as dex:
                while missing and (chunk := dex.read(1024 * 1024)):
                    window = tail + chunk
                    missing = {marker for marker in missing if marker not in window}
                    tail = window[-overlap:]
    if missing:
        raise ValueError("Final Android app lacks Tenjin bridge, SDK or Play install-referrer classes")


def verify_android_app_settings(project, bundle, expected_key_hash):
    # The Godot bridge exposes commerce APIs too. The game adapter's literal calls
    # are restricted to consent, attribution and app opens for this release.
    adapter = project / "scripts/utilities/mobile_install_attribution.gd"
    allowed = {"request_tracking_authorization", "initialize", "set_cache_event_setting",
               "opt_in", "opt_in_params", "opt_out_google_dma", "connect_sdk", "opt_out"}
    code = adapter.read_text()
    targets = re.findall(r'_sdk\.call\("([a-z_]+)"', code)
    if set(targets) != allowed or code.count("_sdk.call") != len(targets):
        raise ValueError("Only consent and install/session measurement calls may reach the Tenjin SDK")
    access_pattern = re.compile(r'/root/Tenjin\b|["\']TenjinSDK["\']|\bTenjin\s*\.')
    for script in (project / "scripts").rglob("*.gd"):
        if script != adapter and access_pattern.search(script.read_text()):
            raise ValueError("Unreviewed Waddle script can access Tenjin")
    settings = (project / "project.godot").read_text()
    key = re.search(r'(?m)^tenjin_android_sdk_key="([A-Za-z0-9_-]+)"$', settings)
    if not key or hashlib.sha256(key[1].encode()).hexdigest() != expected_key_hash:
        raise ValueError("Missing frozen Android SDK key")
    with zipfile.ZipFile(bundle) as archived:
        candidates = [e for e in archived.infolist() if e.filename.endswith("/assets/project.binary")]
        if len(candidates) != 1 or not 0 < candidates[0].file_size <= 4 * 1024 * 1024:
            raise ValueError("Expected signed Godot project settings are missing")
        payload = archived.read(candidates[0])
        if (key[1].encode() not in payload or b"attribution/tenjin_android_sdk_key" not in payload
                or b"attribution/tenjin_ios_sdk_key" in payload):
            raise ValueError("Signed Godot settings differ from Android-only attribution configuration")


def verify_settings(project, receipt):
    platform = receipt.get("platform")
    fields = receipt.get("tenjin_release")
    if (not isinstance(fields, dict) or platform not in ("ios", "android") or fields.get("platform") != platform
            or fields.get("archive_sha256") != ZIP_SHA256 or fields.get("version") != SDK_VERSION
            or receipt.get("leaderboard_environment") != "production" or not (project / "addons/tenjin/plugin.cfg").is_file()):
        raise ValueError("Tenjin release receipt must match the pinned SDK and production platform")
    settings = (project / "project.godot").read_text()
    app = re.search(r"(?ms)^\[attribution\]\n(.*?)(?=^\[|\Z)", settings)
    lines = app[1].splitlines() if app else []
    enabled = [line for line in lines if line.startswith("tenjin_enabled")]
    keys = [line for line in lines if line.startswith("tenjin_") and "_sdk_key" in line]
    pattern = rf'tenjin_{platform}_sdk_key="([A-Za-z0-9_-]{{12,128}})"'
    matched = re.fullmatch(pattern, keys[0]) if len(keys) == 1 else None
    plugins = re.search(r"(?ms)^\[editor_plugins\]\n(.*?)(?=^\[|\Z)", settings)
    if (not matched or enabled != ["tenjin_enabled=true"] or not plugins
            or '"res://addons/tenjin/plugin.cfg"' not in plugins[1]
            or hashlib.sha256(matched[1].encode()).hexdigest() != fields.get("public_sdk_key_sha256")
            or 'Tenjin="*res://addons/tenjin/tenjin.gd"' not in settings.splitlines()):
        raise ValueError("Tenjin requires the pinned public SDK key for this platform and the Godot adapter")
