#!/usr/bin/env python3
"""Fail closed on unexpected release permissions, identity, signing metadata or native alignment."""
import argparse
import hashlib
import json
import pathlib
import re
import struct
import xml.etree.ElementTree as ET
import zipfile

ANDROID = "{http://schemas.android.com/apk/res/android}"
PACKAGE = "com.planner.app"
PERMISSIONS = {
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.RECEIVE_BOOT_COMPLETED",
    PACKAGE + ".DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def manifest_checks(xml, version, code):
    root = ET.fromstring(xml)
    attr = lambda element, name: element.get(ANDROID + name)
    require(root.get("package") == PACKAGE, "Unexpected application ID")
    require(attr(root, "versionName") == version, "Unexpected versionName")
    require(int(attr(root, "versionCode")) == code, "Unexpected versionCode")
    sdk = root.find("uses-sdk")
    require(sdk is not None, "Missing uses-sdk")
    minimum, target = (int(attr(sdk, n)) for n in ("minSdkVersion", "targetSdkVersion"))
    require(minimum == 26 and target >= 36, "Incorrect SDK levels")
    permissions = {attr(p, "name") for p in root if p.tag.startswith("uses-permission")}
    require(permissions <= PERMISSIONS, f"Unexpected permissions: {permissions - PERMISSIONS}")
    require({"android.permission.POST_NOTIFICATIONS", "android.permission.RECEIVE_BOOT_COMPLETED"} <= permissions,
            "Missing required notification/reboot permissions")
    require(attr(root, "sharedUserId") is None, "Shared UID not allowed")
    app = root.find("application")
    require(app is not None, "Missing application")
    require(attr(app, "debuggable") != "true" and attr(app, "testOnly") != "true", "Debug/test application")
    require(attr(app, "allowBackup") == "false", "Backup is not disabled")
    require(attr(app, "usesCleartextTraffic") == "false", "Cleartext is not disabled")
    require(attr(app, "fullBackupContent") == "@xml/planner_backup_rules" and
            attr(app, "dataExtractionRules") == "@xml/planner_data_extraction_rules",
            "Missing explicit backup and device-transfer exclusions")
    require(attr(app, "requestLegacyExternalStorage") != "true" and
            attr(app, "networkSecurityConfig") is None, "Unexpected storage or network override")
    require(all(attr(p, "shell") != "true" and attr(p, "enabled") != "true"
                for p in app.findall("profileable")), "Release app is profileable")
    def qualified(name):
        require(bool(name), "Unnamed Android component")
        return PACKAGE + name if name.startswith(".") else name if "." in name else PACKAGE + "." + name
    expected = {PACKAGE + "." + name for name in
                ("PlannerActionReceiver", "ReminderReceiver", "PlannerBootReceiver", "PlannerWidgetProvider")}
    receivers = {qualified(attr(r, "name")): attr(r, "exported") for r in app.findall("receiver")}
    for name in expected:
        require(receivers.get(name) == "false", f"Unexpected receiver configuration: {name}")
    main = [a for a in app.findall("activity") if qualified(attr(a, "name")) == PACKAGE + ".MainActivity"]
    require(len(main) == 1 and attr(main[0], "exported") == "true", "Missing public launcher activity")
    filters = main[0].findall("intent-filter")
    require(len(filters) == 1 and
            {attr(a, "name") for a in filters[0].findall("action")} == {"android.intent.action.MAIN"} and
            {attr(c, "name") for c in filters[0].findall("category")} == {"android.intent.category.LAUNCHER"} and
            not filters[0].findall("data"), "Unexpected launcher intent filter")
    # AndroidX library components are exported only with system/signature
    # permissions. Validate both exact component and required permission.
    protected = {
        "androidx.profileinstaller.ProfileInstallReceiver": "android.permission.DUMP",
    }
    # No unforeseen exported service, provider, activity or receiver.
    for component in app:
        if component.tag in ("activity", "activity-alias", "receiver", "provider", "service"):
            name = qualified(attr(component, "name"))
            exported = attr(component, "exported")
            require(exported in ("true", "false") or
                    (exported is None and component.find("intent-filter") is None),
                    f"Implicit exported component: {name}")
            require(not name.startswith(PACKAGE + ".StressQa") and
                    attr(component, "grantUriPermissions") != "true" and
                    component.find("grant-uri-permission") is None, f"Unexpected component or URI grant: {name}")
            if exported == "true":
                public = component.tag == "activity" and name == PACKAGE + ".MainActivity"
                guarded = name in protected and attr(component, "permission") == protected[name]
                require(public or guarded, f"Unexpected exported component or permission: {name}")
            require(not name.startswith(("androidx.work.", "androidx.glance.", "androidx.room.")),
                    f"Unused library component was not removed: {name}")
    return {"package": PACKAGE, "versionName": version, "versionCode": code,
            "minSdk": minimum, "targetSdk": target, "permissions": sorted(permissions),
            "privatePlannerReceivers": sorted(expected), "backupDisabled": True,
            "cleartextDisabled": True, "debuggable": False}


def elf_alignments(data, machine):
    require(data[:4] == b"\x7fELF" and data[4] == 2 and data[5] == 1, "Expected little-endian ELF64")
    require(struct.unpack_from("<H", data, 18)[0] == machine, "Wrong ELF architecture")
    phoff = struct.unpack_from("<Q", data, 32)[0]
    size, count = struct.unpack_from("<HH", data, 54)
    require(size >= 56 and phoff + size * count <= len(data), "Invalid program header table")
    alignments = []
    for i in range(count):
        typ, _, offset, vaddr, _, _, _, align = struct.unpack_from("<IIQQQQQQ", data, phoff + i * size)
        if typ == 1:  # PT_LOAD
            require(align >= 16384 and align & (align - 1) == 0 and (vaddr - offset) % 16384 == 0,
                    f"16 KB incompatible PT_LOAD (alignment={align})")
            alignments.append(align)
    require(alignments, "ELF has no loadable segments")
    return alignments


def bundle_checks(path):
    with zipfile.ZipFile(path) as bundle:
        require({"base/res/xml/planner_backup_rules.xml",
                 "base/res/xml/planner_data_extraction_rules.xml"} <= set(bundle.namelist()),
                "Bundle missing backup exclusion resources")
        libraries = {}
        for abi, machine in (("arm64-v8a", 183), ("x86_64", 62)):
            prefix = f"base/lib/{abi}/"
            names = sorted(n for n in bundle.namelist() if n.startswith(prefix) and n.endswith(".so"))
            require({prefix + "libapp.so", prefix + "libflutter.so"} <= set(names), f"Missing Flutter libraries: {abi}")
            libraries[abi] = {n.rsplit("/", 1)[1]: elf_alignments(bundle.read(n), machine) for n in names}
        arm32 = {n.rsplit("/", 1)[1] for n in bundle.namelist()
                 if n.startswith("base/lib/armeabi-v7a/") and n.endswith(".so")}
        require(arm32 == {"libapp.so", "libflutter.so"}, "Unexpected or missing ARM 32-bit libraries")
        require(all(set(libraries[abi]) == {"libapp.so", "libflutter.so"}
                    for abi in ("arm64-v8a", "x86_64")), "Unexpected native library")
        libraries["armeabi-v7a"] = sorted(arm32)
    return libraries



REMOVED_DEX_PREFIXES = ("Landroidx/work/", "Landroidx/glance/", "Landroidx/room/",
                        "Les/antonborri/home_widget/", "Lio/flutter/plugins/pathprovider/")


def dex_removed_classes(data):
    """Use defined classes, not references; Maven inventory separately catches obfuscated code."""
    require(data[:4] == b"dex\n" and len(data) >= 112, "Invalid DEX header")
    u32 = lambda offset: struct.unpack_from("<I", data, offset)[0]
    string_off, type_off, class_count, class_off = (u32(n) for n in (60, 68, 96, 100))
    found = []
    for i in range(class_count):
        type_index = u32(class_off + 32 * i)
        string_index = u32(type_off + 4 * type_index)
        cursor = u32(string_off + 4 * string_index)
        # DEX string_data starts with the ULEB128 UTF-16 length.
        for _ in range(5):
            byte = data[cursor]
            cursor += 1
            if byte < 128:
                break
        else:
            raise ValueError("Invalid DEX string")
        name = data[cursor:data.index(b"\0", cursor)].decode("utf-8", errors="replace")
        if name.startswith(REMOVED_DEX_PREFIXES):
            found.append(name)
    return found


def release_startup_checks(path):
    with zipfile.ZipFile(path) as bundle:
        dex_files = [n for n in bundle.namelist()
                     if re.fullmatch(r"base/dex/classes[0-9]*\.dex", n)]
        require(dex_files, "Bundle contains no DEX")
        found = [name for n in dex_files for name in dex_removed_classes(bundle.read(n))]
        require(not found, f"Removed widget libraries in DEX: {found}")
    return {"redundantWidgetClasses": "absent"}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("bundle", type=pathlib.Path)
    parser.add_argument("manifest", type=pathlib.Path)
    parser.add_argument("config", type=pathlib.Path)
    parser.add_argument("version")
    parser.add_argument("code", type=int)
    parser.add_argument("output", type=pathlib.Path)
    args = parser.parse_args()
    report = manifest_checks(args.manifest.read_text(), args.version, args.code)
    require("PAGE_ALIGNMENT_16K" in args.config.read_text(), "Bundle does not request 16 KB ZIP alignment")
    report["nativeLibraries"] = bundle_checks(args.bundle)
    report["startup"] = release_startup_checks(args.bundle)
    report["bundleSha256"] = hashlib.sha256(args.bundle.read_bytes()).hexdigest()
    report["bundleBytes"] = args.bundle.stat().st_size
    report["status"] = "passed"
    args.output.write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
