#!/usr/bin/env python3
"""Reproducible AAB/APK size and bundletool device download estimates."""
import argparse
import csv
import json
from pathlib import Path
import subprocess
import tempfile
import zipfile


PROFILES = {
    "arm64-api35": (["arm64-v8a", "armeabi-v7a"], 420, 35),
    "arm32-api26": (["armeabi-v7a"], 320, 26),
    "x86_64-api36": (["x86_64"], 420, 36),
}


def archive_size(path):
    groups = {}
    with zipfile.ZipFile(path) as archive:
        for entry in archive.infolist():
            n = entry.filename.removeprefix("base/")
            if n.startswith("lib/"):
                group = "native/" + n.split("/")[1]
            elif n.startswith("dex/") or n.endswith(".dex"):
                group = "dex"
            elif n.startswith("assets/"):
                group = "assets"
            elif n.startswith("res/") or n.startswith("resources."):
                group = "resources"
            else:
                group = "other"
            groups[group] = groups.get(group, 0) + entry.compress_size
    return {"fileBytes": path.stat().st_size, "compressedEntriesByGroup": groups}


def report(bundle, apk, apks, bundletool):
    result = {"aab": archive_size(bundle), "universalApk": archive_size(apk),
              "deviceDownloadEstimateBytes": {}}
    with tempfile.TemporaryDirectory() as temp:
        spec = Path(temp) / "device.json"
        for name, (abis, density, sdk) in PROFILES.items():
            spec.write_text(json.dumps({"supportedAbis": abis, "supportedLocales": ["en"],
                                        "screenDensity": density, "sdkVersion": sdk}))
            output = subprocess.check_output(["java", "-jar", str(bundletool), "get-size", "total",
                                              f"--apks={apks}", f"--device-spec={spec}"], text=True)
            row = next(csv.DictReader(output.splitlines()))
            result["deviceDownloadEstimateBytes"][name] = {
                "min": int(row["MIN"]), "max": int(row["MAX"])}
    return result


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    for name in ("bundle", "apk", "apks", "bundletool", "output"):
        p.add_argument(name, type=Path)
    a = p.parse_args()
    result = report(a.bundle, a.apk, a.apks, a.bundletool)
    a.output.write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result, indent=2))
