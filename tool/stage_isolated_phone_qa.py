#!/usr/bin/env python3
"""Build-only QA namespace. Never modify the production checkout/package."""
import hashlib
import io
import json
import re
import subprocess
import tarfile
from pathlib import Path
import argparse

PRODUCTION = "com.planner.app"
BRANCH = "qa/s24-ultra-physical"
ROOTS = ("android", "lib", "test", "qa")
TOOLS = (
    "bootstrap_android.py", "android_compat_matrix.sh", "android_compat_test.sh",
    "android_emulator_test.sh", "android_preview.py", "android_release_audit.py",
    "android_release_runtime.py", "test_android_release_audit.py",
)
SUFFIXES = {".kt", ".dart", ".xml", ".pro", ".py", ".sh"}


def qa_id(run_id):
    if not re.fullmatch(r"[1-9][0-9]{0,18}", run_id):
        raise ValueError("Expected numeric GitHub Actions run ID")
    return "com.omerscodes.planner.qa.r" + run_id


def digest(data):
    return hashlib.sha256(data).hexdigest()


def transform(source, package):
    if not re.fullmatch(r"com\.omerscodes\.planner\.qa\.r[1-9][0-9]{0,18}", package):
        raise ValueError("Not an isolated QA package")
    paths = [p for name in ROOTS for p in (source/name).rglob("*") if p.is_file() and p.suffix in SUFFIXES]
    paths.extend(source/"tool"/name for name in TOOLS)
    changes = []
    for path in sorted(paths):
        old = path.read_bytes()
        data = old.replace(PRODUCTION.encode(), package.encode())
        data = data.replace(PRODUCTION.replace(".", "/").encode(), package.replace(".", "/").encode())
        data = data.replace(rb"com\.planner\.app", package.replace(".", r"\.").encode())
        # Distinguish the launcher label from the future production app. In-app
        # title, task labels, assets, permissions, data schema, and UI stay the same.
        if path == source/"tool/bootstrap_android.py":
            before = b"'android:label=\"Planner\"'"
            if data.count(before) != 1:
                raise ValueError("Bootstrap launcher label not recognized")
            data = data.replace(before, b"'android:label=\"Planner QA\"'")
        if path == source/"tool/android_preview.py":
            before = b'("Planner","Planner Predicted app: Planner","Predicted app: Planner")'
            if data.count(before) != 1:
                raise ValueError("Launcher selector changed unexpectedly")
            data = data.replace(before, b'("Planner QA","Planner QA Predicted app: Planner QA","Predicted app: Planner QA")')
        if old != data:
            path.write_bytes(data)
            changes.append({"path":str(path.relative_to(source)), "sourceSha256":digest(old),
                            "isolatedSha256":digest(data)})
    if not changes or "APP_ID = \"" + package + "\"" not in (source/"tool/bootstrap_android.py").read_text():
        raise ValueError("QA identity not established")
    for path in paths:
        if PRODUCTION.encode() in path.read_bytes():
            raise ValueError("Production identity remains in Android build sources: " + str(path))
    return changes


def main():
    p=argparse.ArgumentParser()
    p.add_argument("output", type=Path)
    p.add_argument("run_id")
    p.add_argument("source")
    args=p.parse_args()
    source = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    if source != args.source or not re.fullmatch(r"[0-9a-f]{40}", source):
        raise ValueError("Checkout source mismatch")
    if args.output.exists():
        raise ValueError("Refusing reuse of existing staged source")
    args.output.mkdir(parents=True)
    archive=subprocess.check_output(["git","archive","--format=tar",source])
    with tarfile.open(fileobj=io.BytesIO(archive)) as f:
        f.extractall(args.output, filter="data")
    package=qa_id(args.run_id)
    changes=transform(args.output, package)
    identity={"package":package,"source":source,"runId":args.run_id,
              "launcherLabel":"Planner QA","productionPackage":PRODUCTION,
              "classification":"NON-PRODUCTION QA ONLY","changes":changes,
              "pubspecLockSha256":digest((args.output/"pubspec.lock").read_bytes())}
    (args.output/"qa-identity.json").write_text(json.dumps(identity,indent=2)+"\n")
    print(json.dumps({"source":source,"package":package,"changed":len(changes)}))

if __name__=="__main__":
    main()
