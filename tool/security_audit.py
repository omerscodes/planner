#!/usr/bin/env python3
"""Audit exact locked Pub and resolved Maven versions via OSV. Fail closed.

Only public package coordinates are sent, never task data, user data or secrets.
An OSV match is an advisory requiring review, not necessarily exploitable.
"""
import argparse
import json
import pathlib
import re
import sys
import time
import urllib.request
import xml.etree.ElementTree as ET

DOMAINS = {"root", "file", "database", "sharedpref", "external",
           "device_root", "device_file", "device_database", "device_sharedpref"}


def check_backup_rules(root):
    xml = root / "android/app/src/main/res/xml"
    old = ET.parse(xml / "planner_backup_rules.xml").getroot()
    new = ET.parse(xml / "planner_data_extraction_rules.xml").getroot()
    if old.tag != "full-backup-content" or new.tag != "data-extraction-rules":
        raise ValueError("Wrong backup rules root")
    if sorted(child.tag for child in new) != ["cloud-backup", "device-transfer"]:
        raise ValueError("Missing cloud or device transfer rules")
    for element in (old, *new):
        if (any(child.tag != "exclude" or child.get("path") != "." for child in element)
                or {child.get("domain") for child in element} != DOMAINS):
            raise ValueError("Incomplete backup exclusion rules")


def pub_inventory(lock_text):
    packages = lock_text.split("\npackages:\n", 1)[-1].split("\nsdks:", 1)[0]
    entries = re.split(r"(?m)^  ([a-zA-Z0-9_]+):\s*\n", packages)
    rows = []
    for name, body in zip(entries[1::2], entries[2::2]):
        source = re.search(r"(?m)^    source: (\S+)", body)
        version = re.search(r'(?m)^    version: "?([^"\n]+)"?$', body)
        if not source or not version:
            raise ValueError("Unrecognized lock entry for " + name)
        if source.group(1) == "sdk":
            continue  # Flutter / Dart SDK, not an OSV Pub package.
        if source.group(1) != "hosted":
            raise ValueError("Unreviewed Pub source: " + name)
        if not re.search(r'(?m)^      url: "?https://pub\.dev"?$', body):
            raise ValueError("Nonstandard Pub host: " + name)
        if not re.search(r'(?m)^      sha256: "?[a-f0-9]{64}"?$', body):
            raise ValueError("Missing locked package hash: " + name)
        if name in {"home_widget", "path_provider_android", "jni", "jni_flutter"}:
            raise ValueError("Redundant widget dependency: " + name)
        rows.append(dict(ecosystem="Pub", name=name, version=version.group(1)))
    if not rows:
        raise ValueError("No hosted Pub packages found")
    return rows


def maven_inventory(path):
    data = json.loads(path.read_text())
    if not isinstance(data, list) or not data:
        raise ValueError("Missing resolved Maven inventory")
    for row in data:
        if (set(row) != {"ecosystem", "name", "version"} or row["ecosystem"] != "Maven"
                or not isinstance(row["name"], str) or row["name"].count(":") != 1
                or not isinstance(row["version"], str) or not row["version"]
                or any(ch in row["version"] for ch in "+[]()," )):
            raise ValueError("Invalid resolved Maven coordinate")
        if row["name"].startswith(("androidx.work:", "androidx.glance:", "androidx.room:")):
            raise ValueError("Redundant widget dependency: " + row["name"])
    return data


def osv_batch(queries):
    request = urllib.request.Request(
        "https://api.osv.dev/v1/querybatch",
        data=json.dumps({"queries": queries}).encode(),
        headers={"Content-Type": "application/json", "User-Agent": "Planner-Security-Audit/1"})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                return json.load(response)
        except (OSError, ValueError):
            if attempt == 2:
                raise
            time.sleep(3 * (attempt + 1))


def query_all(rows, send=osv_batch):
    findings = []
    for offset in range(0, len(rows), 75):
        batch = rows[offset:offset + 75]
        pending = [(row, None) for row in batch]
        seen = set()
        while pending:
            queries = []
            for row, token in pending:
                query = {"package": {"ecosystem": row["ecosystem"], "name": row["name"]},
                         "version": row["version"]}
                if token:
                    query["page_token"] = token
                queries.append(query)
            results = send(queries).get("results")
            if not isinstance(results, list) or len(results) != len(pending):
                raise ValueError("Incomplete OSV response")
            page = []
            for (row, _), result in zip(pending, results):
                if not isinstance(result, dict) or "error" in result:
                    raise ValueError("Invalid OSV result")
                for vuln in result.get("vulns", []):
                    advisory = vuln["id"]
                    if not isinstance(advisory, str) or not advisory:
                        raise ValueError("Invalid vulnerability ID")
                    finding = {**row, "advisory": advisory}
                    if finding not in findings:
                        findings.append(finding)
                token = result.get("next_page_token")
                if token:
                    identity = (row["ecosystem"], row["name"], row["version"], token)
                    if identity in seen:
                        raise ValueError("Repeated OSV pagination token")
                    seen.add(identity)
                    page.append((row, token))
            pending = page
    return findings


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("lock", type=pathlib.Path)
    parser.add_argument("maven", type=pathlib.Path)
    parser.add_argument("report", type=pathlib.Path)
    args = parser.parse_args()
    report = {"status": "incomplete", "scanner": "OSV querybatch", "scope": "locked hosted Pub packages and resolved Android release runtime Maven modules"}
    try:
        check_backup_rules(pathlib.Path(__file__).resolve().parents[1])
        rows = pub_inventory(args.lock.read_text()) + maven_inventory(args.maven)
        report["inventory"] = rows
        report["pubCount"] = sum(r["ecosystem"] == "Pub" for r in rows)
        report["mavenCount"] = len(rows) - report["pubCount"]
        report["advisories"] = query_all(rows)
        report["status"] = "advisories-found" if report["advisories"] else "no-known-matches"
    except Exception as exc:
        report["error"] = f"{type(exc).__name__}: {exc}"
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps({k: v for k, v in report.items() if k != "inventory"}, indent=2))
    return 0 if report["status"] == "no-known-matches" else 1


if __name__ == "__main__":
    sys.exit(main())
