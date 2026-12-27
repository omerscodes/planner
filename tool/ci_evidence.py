#!/usr/bin/env python3
"""Verify test evidence and pinned SDK identity without extra dependencies."""
import argparse
import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def native_results(directory, source):
    expected = sum(len(re.findall(r"(?m)^\s*@Test(?:\s|$)", p.read_text()))
                   for p in source.rglob("*.kt"))
    if expected < 34:
        raise ValueError(f"Native source test count fell below reviewed floor of 34: {expected}")
    cases = set()
    reports = sorted(directory.rglob("TEST*.xml"))
    if not reports:
        raise ValueError("Missing Android JUnit XML")
    for report in reports:
        root = ET.parse(report).getroot()
        if root.tag not in ("testsuite", "testsuites"):
            raise ValueError("Invalid JUnit report root")
        for suite in root.iter():
            if suite.tag in ("testsuite", "testsuites"):
                if any(int(suite.get(k, "0")) for k in ("failures", "errors", "skipped", "disabled")):
                    raise ValueError("Native test failure, error or skip")
                if int(suite.attrib["tests"]) != len(list(suite.iter("testcase"))):
                    raise ValueError("Incomplete native suite")
        for case in root.iter("testcase"):
            name = (case.attrib["classname"], case.attrib["name"])
            if name in cases or any(case.find(k) is not None for k in ("failure", "error", "skipped")):
                raise ValueError("Native duplicate, failure, error or skip: " + str(name))
            cases.add(name)
    if len(cases) != expected:
        raise ValueError(f"Expected {expected} native tests, got {len(cases)}")
    return len(cases)


def sdk_identity(actual, inventory):
    for key, value in inventory["flutterSdk"].items():
        if actual.get(key) != value:
            raise ValueError(f"Unreviewed Flutter SDK change: {key}: {actual.get(key)!r} != {value!r}")


def flutter_results(path):
    # Dart test JSON reporter. Hidden loader/tear-down events aren't user tests.
    tests, completed = {}, {}
    terminal = None
    for line in path.read_text().splitlines():
        if not line.strip():
            continue
        event = json.loads(line)
        if terminal is not None:
            raise ValueError("Unexpected event after terminal Flutter result")
        # Flutter --machine multiplexes its own process-start envelope with
        # the Dart test reporter. These envelopes do not represent test cases.
        if isinstance(event, list):
            if (not event or any(not isinstance(item, dict) or
                                 item.get("event") != "test.startedProcess" or
                                 not isinstance(item.get("params"), dict)
                                 for item in event)):
                raise ValueError("Unrecognized Flutter machine event envelope")
            continue
        if not isinstance(event, dict):
            raise ValueError("Invalid Flutter test event")
        kind = event.get("type")
        if kind == "error":
            raise ValueError("Flutter test emitted an uncaught error")
        if kind == "testStart":
            t = event["test"]
            if t["id"] in tests:
                raise ValueError("Duplicate Flutter test identity")
            tests[t["id"]] = t.get("hidden", False)
        elif kind == "testDone":
            ident = event["testID"]
            if ident not in tests or ident in completed:
                raise ValueError("Missing or duplicate test start/done")
            completed[ident] = event
        elif kind == "done":
            terminal = event
    visible = [result for ident, result in completed.items()
               if not tests[ident] and not result.get("hidden", False)]
    if (not terminal or terminal.get("success") is not True or set(tests) != set(completed)
            or len(visible) < 143 or any(x.get("result") != "success" or x.get("skipped")
                                        for x in visible)):
        raise ValueError(f"Incomplete Flutter suite or failed/skipped tests (visible={len(visible)})")
    return len(visible)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["native", "sdk", "flutter"])
    parser.add_argument("path", type=Path)
    args = parser.parse_args()
    if args.mode == "native":
        print("Verified native test count:", native_results(args.path, ROOT / "android/app/src/androidTest/kotlin"))
    elif args.mode == "sdk":
        sdk_identity(json.loads(args.path.read_text()), json.loads((ROOT / "docs/ANDROID_DEPENDENCY_INVENTORY.json").read_text()))
        print("Reviewed Flutter/Dart/engine identity matches")
    else:
        print("Verified Flutter test count:", flutter_results(args.path))
