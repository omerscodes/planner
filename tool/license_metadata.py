#!/usr/bin/env python3
"""Informational release-version metadata for every resolved Maven module.

Repository metadata is not an advisory or a deprecation registry. Do not use it
to unconditionally upgrade a transitive dependency or to claim legal clearance.
"""
import concurrent.futures
import hashlib
import io
import zipfile
import json
import pathlib
import sys
import urllib.request
import xml.etree.ElementTree as ET


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "Planner-dependency-review/1"})
    with urllib.request.urlopen(req, timeout=20) as response:
        return response.read()


def guava_evidence(reviewed):
    row = next(x for x in reviewed["maven"] if x["name"] == "com.google.guava:listenablefuture")
    parent = row["poms"][0]["parent"]
    version = parent["version"]
    repo = "https://repo.maven.apache.org/maven2/com/google/guava/"
    parent_url = repo + f"guava-parent/{version}/guava-parent-{version}.pom"
    raw = fetch(parent_url)
    pom = ET.fromstring(raw)
    licenses = [x.findtext("{*}name", default="") for x in pom.findall("{*}licenses/{*}license")]
    if not any("Apache" in x and "2.0" in x for x in licenses):
        raise ValueError("Guava inherited POM license could not be verified")
    source = next(a for a in row["artifacts"] if a["kind"] == "sources")
    source_url = repo + f"listenablefuture/{row['version']}/{source['file']}"
    archive = fetch(source_url)
    if hashlib.sha256(archive).hexdigest() != source["sha256"]:
        raise ValueError("Guava source archive changed since the license review")
    with zipfile.ZipFile(io.BytesIO(archive)) as z:
        text = z.read("com/google/common/util/concurrent/ListenableFuture.java").decode()
    if "Copyright (C) 2007 The Guava Authors" not in text or "Apache License, Version 2.0" not in text:
        raise ValueError("Guava source attribution not confirmed")
    return {"parentPom": parent_url, "parentSha256": hashlib.sha256(raw).hexdigest(),
            "licenses": licenses, "sourceUrl": source_url,
            "sourceSha256": source["sha256"], "copyright": "Copyright (C) 2007 The Guava Authors"}


def check(row):
    group, name = row["name"].split(":", 1)
    if group == "io.flutter":
        return {**row, "status": "pinned-to-reviewed-flutter-engine"}
    repo = ("https://dl.google.com/dl/android/maven2/"
            if group.startswith("androidx.") else "https://repo.maven.apache.org/maven2/")
    url = repo + group.replace(".", "/") + "/" + name + "/maven-metadata.xml"
    try:
        xml = ET.fromstring(fetch(url))
        versions = [e.text for e in xml.findall("./versioning/versions/version")]
        return {**row, "status": "retrieved", "metadataUrl": url,
                "versionListed": row["version"] in versions,
                "release": xml.findtext("./versioning/release"),
                "latest": xml.findtext("./versioning/latest"),
                "lastUpdated": xml.findtext("./versioning/lastUpdated")}
    except (OSError, ValueError, ET.ParseError) as exc:
        return {**row, "status": "unavailable", "metadataUrl": url,
                "error": type(exc).__name__ + ": " + str(exc)}


if __name__ == "__main__":
    rows = json.loads(pathlib.Path(sys.argv[1]).read_text())
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        report = list(pool.map(check, rows))
    path = pathlib.Path(sys.argv[2])
    path.parent.mkdir(parents=True, exist_ok=True)
    reviewed = json.loads(pathlib.Path(sys.argv[3]).read_text())
    guava = guava_evidence(reviewed)
    path.write_text(json.dumps({"modules": report, "listenablefutureEvidence": guava}, indent=2) + "\n")
    print("Guava parent POM and exact source archive: Apache-2.0 and copyright verified")
    print("Maven version metadata:", {s: sum(x["status"] == s for x in report)
          for s in sorted({x["status"] for x in report})})
