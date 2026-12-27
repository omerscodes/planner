#!/usr/bin/env python3
"""Fail closed on a changed reviewed Android dependency/license inventory.

The reviewed inventory records upstream evidence and decisions. This gate checks
identities and packaged notice bytes; it does not infer legal compatibility.
"""
import argparse
import gzip
import hashlib
import json
import pathlib
import re
import zipfile

ASSET = "assets/licenses/android_third_party.json"
INVENTORY = "docs/ANDROID_DEPENDENCY_INVENTORY.json"
FLUTTER_PREFIX = "assets/flutter_assets/"
SEPARATOR = "\n" + "-" * 80 + "\n"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def require(value, message):
    if not value:
        raise ValueError(message)


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def coordinates(rows):
    pairs = [(r["name"], r["version"]) for r in rows]
    require(len(pairs) == len(set(pairs)), "Duplicate Maven coordinate")
    return set(pairs)


def notices_names(raw):
    text = gzip.decompress(raw).decode("utf-8")
    sections = text.split(SEPARATOR)
    names = {line.strip() for section in sections
             for line in section.strip().split("\n\n", 1)[0].splitlines()}
    require(len(sections) > 1 and "flutter" in names and "dart" in names,
            "Incomplete Flutter engine license collection")
    return names, len(sections)


def verify_source(root, lock, maven, flutter_version):
    reviewed = read_json(root / INVENTORY)
    asset = (root / ASSET).read_bytes()
    require(sha(lock.read_bytes()) == reviewed["pubLockSha256"],
            "Pub lock changed: review ALL affected dependency licenses")
    actual_graph = read_json(maven)
    expected = coordinates(reviewed["maven"])
    actual = coordinates(actual_graph)
    require(actual == expected,
            "Maven graph changed: added=%s removed=%s" %
            (sorted(actual - expected), sorted(expected - actual)))
    actual_sdk = read_json(flutter_version)
    for key, value in reviewed["flutterSdk"].items():
        require(actual_sdk.get(key) == value,
                "Flutter SDK/engine revision changed: review license evidence (" + key + ")")
    require(sha(asset) == reviewed["supplementSha256"],
            "Supplemental license bytes do not match reviewed inventory")
    data = json.loads(asset)
    require(data.get("format") == 1 and isinstance(data.get("entries"), list),
            "Invalid supplemental notice format")
    labels = set()
    for entry in data["entries"]:
        require(isinstance(entry.get("packages"), list) and entry["packages"],
                "Notice without associated package")
        require(all(isinstance(p, str) and p.strip() for p in entry["packages"]),
                "Invalid license package label")
        require(isinstance(entry.get("text"), str) and len(entry["text"].strip()) > 40,
                "Missing notice text")
        labels.update(entry["packages"])
    for row in reviewed["maven"]:
        if row["noticeLocation"] == "supplement":
            require(row["name"] + " " + row["version"] in labels,
                    "Missing supplemental license for " + row["name"])
        else:
            require(row["noticeLocation"] == "flutter-engine" and
                    row["name"].startswith("io.flutter:"),
                    "Unreviewed Maven notice location")
    require("Material Icons font (Google LLC)" in labels and
            "Material Design star vector (Google)" in labels,
            "Missing icon licensing")
    return reviewed, asset


def verify_archive(path, reviewed, asset):
    prefix = "base/" if path.suffix == ".aab" else ""
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        require(len(names) == len(set(names)), "Duplicate ZIP entries")
        def exact(name):
            return z.read(prefix + FLUTTER_PREFIX + name)
        require(exact(ASSET) == asset, "Packaged supplemental license mismatch")
        headers, sections = notices_names(exact("NOTICES.Z"))
        omitted = set(reviewed["requiredFlutterNoticeNames"]) - headers
        require(not omitted, "Missing automatic Flutter license groups: " + str(sorted(omitted)))
        require(exact("fonts/MaterialIcons-Regular.otf"), "Missing licensed Material Icons font")
        native = sorted(n for n in names if n.startswith(prefix + "lib/") and n.endswith(".so"))
        require(native and {n.rsplit("/", 1)[-1] for n in native} == {"libapp.so", "libflutter.so"},
                "Unexpected native library: update licensing inventory")
        # AAB keeps resource path names; universal APK may shorten them.
        if prefix:
            require(not any(re.fullmatch(r"base/res/mipmap[^/]*/ic_launcher(?:_round)?\.png", n) for n in names),
                    "Unreviewed template launcher PNG in bundle")
            require(any(n.startswith("base/res/mipmap") and n.endswith("/ic_launcher.xml") for n in names),
                    "Planner launcher XML missing")
        return {"file": path.name, "sha256": sha(path.read_bytes()),
                "automaticNoticeSections": sections,
                "automaticNoticeNames": len(headers),
                "nativeLibraries": native,
                "supplementSha256": sha(asset)}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("root", type=pathlib.Path)
    p.add_argument("lock", type=pathlib.Path)
    p.add_argument("maven", type=pathlib.Path)
    p.add_argument("flutter_version", type=pathlib.Path)
    p.add_argument("--archive", type=pathlib.Path, action="append", default=[])
    p.add_argument("--report", type=pathlib.Path)
    args = p.parse_args()
    reviewed, asset = verify_source(args.root, args.lock, args.maven, args.flutter_version)
    results = [verify_archive(path, reviewed, asset) for path in args.archive]
    summary = {"status": "passed", "pubCount": len(reviewed["pub"]),
               "mavenCount": len(reviewed["maven"]),
               "supplementSha256": sha(asset), "archives": results,
               "scope": "reviewed inventory and notice presence; not legal clearance"}
    if args.report:
        args.report.write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
