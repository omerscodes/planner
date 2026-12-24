#!/usr/bin/env python3
"""Fail closed on unexpected release permissions, identity, signing metadata or native alignment."""
import argparse
import hashlib
import json
import pathlib
import struct
import xml.etree.ElementTree as ET
import zipfile

ANDROID = "{http://schemas.android.com/apk/res/android}"
PACKAGE = "com.planner.app"
PERMISSIONS = {
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.RECEIVE_BOOT_COMPLETED",
    "android.permission.WAKE_LOCK",  # WorkManager/Glance scheduling dependency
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
    app = root.find("application")
    require(app is not None, "Missing application")
    require(attr(app, "debuggable") != "true" and attr(app, "testOnly") != "true", "Debug/test application")
    require(attr(app, "allowBackup") == "false", "Backup is not disabled")
    require(attr(app, "usesCleartextTraffic") == "false", "Cleartext is not disabled")
    expected = {"PlannerActionReceiver": "false", "ReminderReceiver": "false",
                "PlannerBootReceiver": "false", "PlannerWidgetProvider": "true"}
    receivers = {attr(r, "name").split(".")[-1]: attr(r, "exported") for r in app.findall("receiver")}
    for name, exported in expected.items():
        require(receivers.get(name) == exported, f"Unexpected receiver configuration: {name}")
    # AndroidX library components are exported only with system/signature
    # permissions. Validate both exact component and required permission.
    protected = {
        "androidx.glance.appwidget.GlanceRemoteViewsService": "android.permission.BIND_REMOTEVIEWS",
        "androidx.work.impl.background.systemjob.SystemJobService": "android.permission.BIND_JOB_SERVICE",
        "androidx.profileinstaller.ProfileInstallReceiver": "android.permission.DUMP",
    }
    # No unforeseen exported service, provider, activity or receiver.
    for component in app:
        if component.tag in ("activity", "activity-alias", "receiver", "provider", "service"):
            name = attr(component, "name")
            if attr(component, "exported") == "true":
                public = name in (".MainActivity", PACKAGE + ".MainActivity",
                                  ".PlannerWidgetProvider", PACKAGE + ".PlannerWidgetProvider")
                guarded = name in protected and attr(component, "permission") == protected[name]
                require(public or guarded, f"Unexpected exported component or permission: {name}")
            require(name not in ("androidx.work.impl.foreground.SystemForegroundService",
                                 "androidx.work.impl.diagnostics.DiagnosticsReceiver"),
                    f"Unused library component was not removed: {name}")
    return {"package": PACKAGE, "versionName": version, "versionCode": code,
            "minSdk": minimum, "targetSdk": target, "permissions": sorted(permissions)}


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
        libraries = {}
        for abi, machine in (("arm64-v8a", 183), ("x86_64", 62)):
            prefix = f"base/lib/{abi}/"
            names = sorted(n for n in bundle.namelist() if n.startswith(prefix) and n.endswith(".so"))
            require({prefix + "libapp.so", prefix + "libflutter.so"} <= set(names), f"Missing Flutter libraries: {abi}")
            libraries[abi] = {n.rsplit("/", 1)[1]: elf_alignments(bundle.read(n), machine) for n in names}
        arm32 = {n.rsplit("/", 1)[1] for n in bundle.namelist()
                 if n.startswith("base/lib/armeabi-v7a/") and n.endswith(".so")}
        require(arm32 <= set(libraries["arm64-v8a"]), "ARM 32-bit libraries without 64-bit counterpart")
        libraries["armeabi-v7a"] = sorted(arm32)
    return libraries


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
    report["bundleSha256"] = hashlib.sha256(args.bundle.read_bytes()).hexdigest()
    report["bundleBytes"] = args.bundle.stat().st_size
    report["status"] = "passed"
    args.output.write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
