"""Audit optional, unactivated billing references in the pinned Tenjin Android SDK."""
import re
import shutil
import struct
import subprocess
import tempfile
from pathlib import Path

SDK_CLASS = "Lcom/tenjin/android/TenjinSDK;"
BRIDGE = "Lcom/tenjin/godot/TenjinGodotPlugin;"
BILLING = b"com/android/billingclient/"
OPTIONAL_OWNER = re.compile(r"Lcom/tenjin/android/(?:TenjinSDK|PlayBillingAutoTracker(?:\$[A-Za-z0-9_$]+)?);")
PURCHASE_CALL = re.compile(r"Lcom/tenjin/(android/TenjinSDK|godot/TenjinGodotPlugin);\."
                           r"(enableAuto(?:Subscription|Purchase)Tracking|transaction(?:WithDataSignature)?|subscription):")
VENDOR_CALLS = {
    (SDK_CLASS, "j", "enableAutoSubscriptionTracking"), (SDK_CLASS, "j", "enableAutoPurchaseTracking"),
    (SDK_CLASS, "h", "transaction"), (SDK_CLASS, "transaction", "transaction"),
    ("Lcom/tenjin/android/TenjinSDK$2;", "a", "transaction"),
    (BRIDGE, "transaction", "transaction"), (BRIDGE, "transactionWithDataSignature", "transaction"),
    (BRIDGE, "subscription", "subscription"),
}
# All 18 descriptors in the reviewed 2.0.1 SDK refer to Google's optional,
# compile-only API. Never accept a new descriptor, an implementation or a reflective name.
OPTIONAL_TYPES = {("Lcom/android/billingclient/api/" + name + ";").encode() for name in (
    "BillingClient", "BillingClient$Builder", "BillingClientStateListener", "BillingResult",
    "PendingPurchasesParams", "PendingPurchasesParams$Builder", "ProductDetails",
    "ProductDetails$OneTimePurchaseOfferDetails", "ProductDetailsResponseListener", "Purchase",
    "PurchasesResponseListener", "PurchasesUpdatedListener", "QueryProductDetailsParams",
    "QueryProductDetailsParams$Builder", "QueryProductDetailsParams$Product",
    "QueryProductDetailsParams$Product$Builder", "QueryPurchasesParams", "QueryPurchasesParams$Builder")}


def audit_disassembly(lines, markers, expected_classes):
    owner, method = "", ""
    classes = 0
    optional = set()
    invocations = set()
    for line in lines:
        text = line.strip()
        if text.startswith("Class descriptor"):
            owner = text.split("'", 2)[1]
            method = ""
            classes += 1
            if any(marker in owner.encode() for marker in markers):
                raise ValueError("Android package defines a forbidden billing class")
        elif text.startswith("name          :"):
            method = text.split("'", 2)[1]
        if "billingclient/" in text or "billingclient." in text:
            names = re.findall(r"Lcom/android/billingclient/[A-Za-z0-9_/$]+;", text)
            if not names or not OPTIONAL_OWNER.fullmatch(owner) or any(name.encode() not in OPTIONAL_TYPES for name in names):
                raise ValueError("Android app uses Play Billing outside audited optional Tenjin code")
            optional.update(names)
        if "invoke-" in text and "Lcom/tenjin/" in text:
            target = PURCHASE_CALL.search(text)
            if target:
                call = (owner, method, target[2])
                if target[1] != "android/TenjinSDK" or call not in VENDOR_CALLS:
                    raise ValueError("Unexpected entry point to Android purchase or subscription tracking")
                invocations.add(call)
    if classes != expected_classes:
        raise ValueError("Incomplete Android DEX class disassembly")
    return {"class_definitions": classes, "optional_billing_descriptors": sorted(optional),
            "pinned_vendor_purchase_references": [list(c) for c in sorted(invocations)]}


def audit_dex(archive, name, dexdump, markers):
    tool = Path(dexdump)
    if not tool.is_absolute() or tool.is_symlink() or not tool.is_file():
        raise ValueError("Android build-tools dexdump required for Tenjin audit")
    with tempfile.TemporaryDirectory(prefix="waddle-dex-audit-") as temp:
        code = Path(temp) / "classes.dex"
        with archive.open(name) as source, code.open("xb") as destination:
            shutil.copyfileobj(source, destination)
        with code.open("rb") as dex:
            header = dex.read(112)
        if len(header) != 112 or not header.startswith(b"dex\n") or code.stat().st_size != struct.unpack_from("<I",header,32)[0]:
            raise ValueError("Invalid DEX header in Android attribution audit")
        with subprocess.Popen([str(tool), "-d", str(code)], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                              text=True, errors="replace") as process:
            try:
                result = audit_disassembly(process.stdout, markers, struct.unpack_from("<I",header,96)[0])
            finally:
                process.stdout.close()
            if process.wait():
                raise ValueError("Android build-tools rejected the DEX payload")
        return result
