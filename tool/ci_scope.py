#!/usr/bin/env python3
"""Conservative CI routing. An uncertain diff always runs the full matrix."""
import json
import os
import re
import subprocess
from pathlib import Path

ROOT_DOCS = {"README.md", "CHANGELOG.md", "ARCHITECTURE.md",
             "TROUBLESHOOTING.md", "BUILD_TRIAGE.md", "MILESTONE2.md", "MILESTONE3.md"}


def documentation(path):
    return (path in ROOT_DOCS or
            (path.startswith("docs/") and path.endswith(".md")) or
            re.fullmatch(r"docs/releases/[A-Za-z0-9._-]+\.json", path) is not None)


def classify(paths):
    if not paths:
        return dict(android=True, swift=True, reason="unknown-or-empty-diff")
    changes = [p for p in paths if not documentation(p)]
    android_prefixes = ("lib/", "assets/", "android/", "test/", "qa/", "tool/", "store/", "docs/", ".github/")
    android_files = {"pubspec.yaml", "pubspec.lock", "analysis_options.yaml",
                     "AndroidManifest.additions.xml", "LICENSE", "THIRD_PARTY_NOTICES.md", ".gitignore"}
    swift = any(p.startswith(("ios/", "ci/")) or p == ".github/workflows/ci.yml" or
                (not p.startswith(android_prefixes) and p not in android_files)
                for p in changes)
    android = any(not (p.startswith("ios/") or p == "ci/decode_check.swift") for p in changes)
    return dict(android=android, swift=swift, reason="classified-diff")


def git(*args):
    return subprocess.check_output(["git", *args], stderr=subprocess.STDOUT)


def changed_paths(event, payload, head):
    if not re.fullmatch(r"[0-9a-f]{40}", head):
        raise ValueError("Missing checkout SHA")
    base = (payload["pull_request"]["base"]["sha"] if event == "pull_request"
            else payload["before"] if event == "push" else None)
    if not isinstance(base, str) or not re.fullmatch(r"[0-9a-f]{40}", base):
        raise ValueError("Missing baseline SHA")
    if git("rev-parse", "HEAD").decode().strip() != head:
        raise ValueError("Checkout SHA mismatch")
    git("merge-base", "--is-ancestor", base, head)
    # No rename detection: moving a source file into docs must still test its deletion.
    return [os.fsdecode(p) for p in git("diff", "--name-only", "--no-renames", "-z",
                                        base, head).split(b"\0") if p]


def main():
    try:
        event = os.environ["GITHUB_EVENT_NAME"]
        payload = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
        paths = changed_paths(event, payload, os.environ["GITHUB_SHA"])
        scope = classify(paths)
    except (KeyError, TypeError, ValueError, OSError, subprocess.CalledProcessError):
        scope = classify(None)
    print(json.dumps(scope))
    if int(os.environ.get("GITHUB_RUN_ATTEMPT", "1")) > 1:
        print("::warning::This is a rerun. Compare the previous attempt; a passing retry does not resolve a flaky test.")
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as out:
        for key, value in scope.items():
            out.write(f"{key}={str(value).lower()}\n")


if __name__ == "__main__":
    main()
