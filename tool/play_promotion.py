#!/usr/bin/env python3
"""Promote only the exact tested QA AAB payload. No Play API or private key here."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

from android_release_audit import manifest_checks, bundle_checks, release_startup_checks
from license_gate import verify_source, verify_archive
from security_audit import pub_inventory, maven_inventory

ROOT = Path(__file__).resolve().parents[1]
QA = "Planner-QA-DO-NOT-UPLOAD"
FINAL = "Planner-Play-Upload.aab"
BUNDLETOOL_SHA = "a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29"
PACKAGE = "com.planner.app"

def require(ok, message):
    if not ok:
        raise ValueError(message)

def sha(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))

def write_json(path, value):
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n", encoding="utf-8")

def fingerprint(value):
    result = re.sub(r"[:\s]", "", value).upper()
    require(re.fullmatch("[A-F0-9]{64}", result), "Invalid certificate fingerprint")
    return result

def version(root):
    rows = re.findall(r"^version:\s*([^\s+]+)\+([0-9]+)\s*$",
                      (root / "pubspec.yaml").read_text(), re.M)
    require(len(rows) == 1, "Expected one explicit versionName+versionCode")
    name, code = rows[0]
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?", name),
            "Invalid release version name")
    require(1 <= int(code) <= 2100000000, "Version code outside Play limits")
    return name, int(code)

def check_version(root, expected, highest):
    name, code = version(root)
    require(re.fullmatch(r"[0-9]+", expected or "") and int(expected) == code,
            "Explicit intended versionCode must match pubspec.yaml")
    require(re.fullmatch(r"[0-9]+", highest or "") and 0 <= int(highest) < code,
            "VersionCode must exceed owner-confirmed highest already used in Play")
    return name, code

def signature(name):
    n = name.upper()
    if not n.startswith("META-INF/"):
        return False
    rest = n[len("META-INF/"):]
    return "/" not in rest and (rest == "MANIFEST.MF" or rest.endswith(
        (".SF", ".RSA", ".DSA", ".EC")) or rest.startswith("SIG-"))

def entries(z):
    found = set()
    for info in z.infolist():
        n = info.filename
        require(n and n not in found and not n.startswith("/") and "\\" not in n and
                all(p not in ("..", ".", "") for p in n.rstrip("/").split("/")) and
                not (info.flag_bits & 1), "Unsafe, duplicate or encrypted ZIP entry")
        found.add(n)
        # Strictly reject ambiguous case variants for all entries, since Java
        # signature metadata is matched case-insensitively.
        require(len({x.casefold() for x in found}) == len(found), "Ambiguous ZIP entry")
        yield info

def payload(path):
    values = {}
    with zipfile.ZipFile(path) as z:
        for info in entries(z):
            if info.is_dir() or signature(info.filename):
                continue
            with z.open(info) as f:
                digest = hashlib.file_digest(f, "sha256").hexdigest()
            values[info.filename] = {"sha256": digest, "bytes": info.file_size}
    require(values, "Empty payload")
    return values

def payload_hash(values):
    return hashlib.sha256(json.dumps(values, sort_keys=True, separators=(",", ":")).encode()).hexdigest()

def strip_signature(source, dest):
    original = payload(source)
    with zipfile.ZipFile(source) as z, zipfile.ZipFile(dest, "x", allowZip64=True) as out:
        for info in entries(z):
            if info.is_dir() or signature(info.filename):
                continue
            with z.open(info) as f, out.open(info, "w", force_zip64=False) as target:
                shutil.copyfileobj(f, target)
    require(payload(dest) == original, "Payload changed during removal of QA signature")
    return original

def checked_java(root, *args):
    subprocess.run(["java", str(root / "tool/BundleSigner.java"), *map(str, args)], check=True)

def exact_bundletool(path):
    require(sha(path) == BUNDLETOOL_SHA, "Bundletool SHA-256 mismatch")

def bundletool_output(tool, *args):
    return subprocess.check_output(["java", "-jar", str(tool), *map(str, args)], text=True)

def audit_actual(root, tool, aab, name, code):
    exact_bundletool(tool)
    bundletool_output(tool, "validate", "--bundle=" + str(aab))
    manifest = bundletool_output(tool, "dump", "manifest", "--module=base", "--bundle=" + str(aab))
    config = bundletool_output(tool, "dump", "config", "--bundle=" + str(aab))
    require("PAGE_ALIGNMENT_16K" in config, "Missing 16 KB packaging alignment")
    identity = manifest_checks(manifest, name, code)
    bundle_checks(aab)
    release_startup_checks(aab)
    backup = subprocess.check_output(["java", "--class-path", str(tool),
                                      str(root / "tool/BackupRuleAudit.java"), str(aab)], text=True)
    require("27 exclusions" in backup, "Backup rule audit failed")
    return identity

def capture(root, qa, source, run):
    require(re.fullmatch("[a-f0-9]{40}", source or "") and re.fullmatch("[0-9]+", run or ""),
            "Missing GitHub run/source identity")
    require(subprocess.check_output(["git", "-C", str(root), "rev-parse", "HEAD"], text=True).strip() == source,
            "Source checkout mismatch")
    name, code = version(root)
    record = {"format": 1, "mode": "qa-not-for-play", "sourceSha": source, "runId": run,
              "package": PACKAGE, "versionName": name, "versionCode": code,
              "aabSha256": sha(qa / (QA + ".aab")), "apkSha256": sha(qa / (QA + ".apk")),
              "lockSha256": sha(root / "pubspec.lock"), "payloadSha256": payload_hash(payload(qa / (QA + ".aab")))}
    write_json(qa / "qa-provenance.json", record)

def verify_evidence(root, qa, runtime4, runtime16, security, source, run, name, code):
    aab, apk = qa / (QA + ".aab"), qa / (QA + ".apk")
    aab_hash, apk_hash = sha(aab), sha(apk)
    record = read_json(qa / "qa-provenance.json")
    require(record == {"format": 1, "mode": "qa-not-for-play", "sourceSha": source, "runId": run,
                       "package": PACKAGE, "versionName": name, "versionCode": code,
                       "aabSha256": aab_hash, "apkSha256": apk_hash,
                       "lockSha256": sha(root / "pubspec.lock"), "payloadSha256": payload_hash(payload(aab))},
            "QA provenance/source/hash mismatch")
    checks = (qa / "SHA256SUMS").read_text().splitlines()
    require(set(checks) == {f"{aab_hash}  {QA}.aab", f"{apk_hash}  {QA}.apk"} and len(checks) == 2,
            "QA checksum manifest mismatch")
    require(sha(qa / "pubspec.lock") == record["lockSha256"], "QA Pub dependency lock differs")
    audit = read_json(qa / "audit.json")
    require(audit.get("status") == "passed" and audit.get("bundleSha256") == aab_hash and
            audit.get("package") == PACKAGE and audit.get("versionName") == name and
            audit.get("versionCode") == code and audit.get("minSdk") == 26 and
            isinstance(audit.get("targetSdk"), int) and audit["targetSdk"] >= 36 and
            audit.get("debuggable") is False and audit.get("backupDisabled") is True and
            audit.get("cleartextDisabled") is True, "QA manifest/technical audit missing or failed")
    licenses = read_json(qa / "license-audit.json")
    require(licenses.get("status") == "passed" and
            {(x["file"], x["sha256"]) for x in licenses["archives"]} ==
            {(aab.name, aab_hash), (apk.name, apk_hash)}, "QA license audit does not cover exact artifacts")
    for path, api, page in ((runtime4, 36, 4096), (runtime16, 35, 16384)):
        r = read_json(path / "result.json")
        require(r.get("status") == "passed" and r.get("apkSha256") == apk_hash and
                r.get("api") == api and r.get("pageSize") == page and r.get("expectedPageSize") == page and
                all(r.get(k) is True for k in ("taskCompletionPersisted", "runAsRejected",
                                               "externalToggleDidNotChangeTask")),
                "Release runtime test missing, failed, or for a different APK")
    report = read_json(security / "dependency-audit.json")
    coords = lambda rows: sorted((x["ecosystem"], x["name"], x["version"]) for x in rows)
    expected = pub_inventory((qa / "pubspec.lock").read_text()) + maven_inventory(qa / "maven-runtime.json")
    require(report.get("status") == "no-known-matches" and report.get("advisories") == [] and
            coords(report["inventory"]) == coords(expected), "Security scan missing/failed or wrong dependencies")
    # This same-run artifact is downloaded only after security-dependencies succeeded;
    # that job enforces both source and history scan exit codes.
    require(all((security / n).is_file() for n in ("source-secret-scan.txt", "history-secret-scan.txt")),
            "Missing secret scan evidence")
    reviewed, asset = verify_source(root, qa / "pubspec.lock", qa / "maven-runtime.json", qa / "flutter-version.json")
    verify_archive(aab, reviewed, asset)
    verify_archive(apk, reviewed, asset)
    cert = fingerprint((qa / "signing-cert-sha256.txt").read_text())
    require("CN=Planner QA ONLY" in (qa / "apksigner.txt").read_text() and re.search(
        r"certificate SHA-256 digest:\s*" + cert, (qa / "apksigner.txt").read_text(), re.I),
        "QA APK signer evidence mismatch")
    return record, cert

def dry_run(args):
    # Same-run safe rehearsal: verify real QA and exercise removal of signature
    # in temporary storage. No signing, secret, retained unsigned bundle or output AAB.
    name, code = version(ROOT)
    require(subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True).strip() == args.source,
            "Source checkout mismatch")
    record, cert = verify_evidence(ROOT, args.qa, args.runtime4, args.runtime16, args.security,
                                  args.source, args.run, name, code)
    aab = args.qa / (QA + ".aab")
    checked_java(ROOT, "verify", aab, cert, "qa")
    audit_actual(ROOT, args.bundletool, aab, name, code)
    with tempfile.TemporaryDirectory(prefix="planner-dry-run-") as tmp:
        unsigned = Path(tmp) / "unsigned-local-only.aab"
        require(payload_hash(strip_signature(aab, unsigned)) == record["payloadSha256"],
                "Unsigned rehearsal payload differs")
        audit_actual(ROOT, args.bundletool, unsigned, name, code)
    args.report.parent.mkdir(parents=True, exist_ok=False)
    write_json(args.report, {**record, "status": "dry-run-passed", "qaCertSha256": cert,
                            "signing": "not performed", "publication": "not performed"})
    print("Exact QA payload promotion rehearsal passed; no upload key or signed candidate")

def prepare(args):
    subprocess.run([sys.executable, str(ROOT / "store/google-play/play_publication_preflight.py")], check=True)
    name, code = check_version(ROOT, args.version_code, args.highest)
    require(args.source == args.approved_source and re.fullmatch("[a-f0-9]{40}", args.source),
            "Protected environment must approve exact source SHA")
    require(subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True).strip() == args.source,
            "Source checkout mismatch")
    require(args.confirmation == "PREPARE PLAY AAB", "Explicit owner dispatch confirmation required")
    expected = fingerprint(args.upload_cert)
    aab = args.qa / (QA + ".aab")
    record, qa_cert = verify_evidence(ROOT, args.qa, args.runtime4, args.runtime16, args.security,
                                      args.source, args.run, name, code)
    require(expected != qa_cert, "Upload certificate equals QA certificate")
    checked_java(ROOT, "verify", aab, qa_cert, "qa")
    audit_actual(ROOT, args.bundletool, aab, name, code)
    args.stage.mkdir(mode=0o700, parents=True, exist_ok=False)
    unsigned = args.stage / "unsigned-not-for-upload.aab"
    original = strip_signature(aab, unsigned)
    require(payload_hash(original) == record["payloadSha256"], "Unexpected unsigned payload")
    audit_actual(ROOT, args.bundletool, unsigned, name, code)
    write_json(args.stage / "prepared.json", {**record, "qaCertSha256": qa_cert,
               "uploadCertSha256": expected, "highestPlayVersionCode": int(args.highest),
               "unsignedSha256": sha(unsigned), "review": "same-run checks passed; not signed or published"})
    print("Prepared exact audited payload; no upload key accessed")

def finalize(args):
    prep = read_json(args.stage / "prepared.json")
    aab = args.qa / (QA + ".aab")
    unsigned = args.stage / "unsigned-not-for-upload.aab"
    signed = args.stage / "signed-not-yet-verified.aab"
    require(version(ROOT) == (prep["versionName"], prep["versionCode"]) and
            subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True).strip() == args.source,
            "Checked-out version/source changed")
    require(sha(aab) == prep["aabSha256"] and sha(unsigned) == prep["unsignedSha256"] and
            prep["sourceSha"] == args.source and prep["runId"] == args.run and
            fingerprint(args.upload_cert) == prep["uploadCertSha256"], "Promotion receipt mismatch")
    require(payload(aab) == payload(unsigned) == payload(signed) and
            payload_hash(payload(signed)) == prep["payloadSha256"], "Signed bundle payload differs from tested QA")
    checked_java(ROOT, "verify", signed, prep["uploadCertSha256"], "upload")
    identity = audit_actual(ROOT, args.bundletool, signed, prep["versionName"], prep["versionCode"])
    reviewed, asset = verify_source(ROOT, args.qa / "pubspec.lock", args.qa / "maven-runtime.json",
                                    args.qa / "flutter-version.json")
    license_result = verify_archive(signed, reviewed, asset)
    require(not args.out.exists(), "Refusing to overwrite or reuse final artifact directory")
    # Stage all deliverables before atomic rename. Only the approved AAB and
    # public evidence are deliverable; no APK, unsigned APK/AAB, or key.
    delivery = args.stage / "delivery"
    delivery.mkdir(mode=0o700, exist_ok=False)
    shutil.copyfile(signed, delivery / FINAL)
    final_hash = sha(delivery / FINAL)
    require(final_hash == sha(signed), "Final copy hash mismatch")
    write_json(delivery / "release-receipt.json", {**prep, "status": "verified-upload-candidate-not-published",
        "identity": identity, "signedAabSha256": final_hash, "signedAabBytes": signed.stat().st_size,
        "licenseAudit": {**license_result, "file": FINAL},
        "runtimeCoverage": "same compiled payload, QA signer only; Play-delivered runtime not verified",
        "publication": "manual owner upload only; not submitted"})
    (delivery / "SHA256SUMS").write_text(f"{final_hash}  {FINAL}\n")
    os.rename(delivery, args.out)
    print("Verified upload candidate and public receipt; no Play submission")

def main():
    p = argparse.ArgumentParser()
    cmds = p.add_subparsers(dest="command", required=True)
    cap = cmds.add_parser("capture")
    cap.add_argument("--qa", type=Path, required=True)
    cap.add_argument("--source", required=True)
    cap.add_argument("--run", required=True)
    for command in ("prepare", "finalize", "dry-run"):
        q = cmds.add_parser(command)
        for key in (("qa", "bundletool") if command == "dry-run" else ("qa", "stage", "bundletool")):
            q.add_argument("--" + key, type=Path, required=True)
        for key in (("source", "run") if command == "dry-run" else ("source", "run", "upload-cert")):
            q.add_argument("--" + key, required=True)
        if command in ("prepare", "dry-run"):
            for key in ("runtime4", "runtime16", "security"):
                q.add_argument("--" + key, type=Path, required=True)
            if command == "prepare":
                for key in ("version-code", "highest", "approved-source", "confirmation"):
                    q.add_argument("--" + key, required=True)
            else:
                q.add_argument("--report", type=Path, required=True)
        else:
            q.add_argument("--out", type=Path, required=True)
    args = p.parse_args()
    try:
        if args.command == "capture":
            capture(ROOT, args.qa, args.source, args.run)
        elif args.command == "prepare":
            prepare(args)
        elif args.command == "dry-run":
            dry_run(args)
        else:
            finalize(args)
    except (ValueError, OSError, KeyError, TypeError, subprocess.SubprocessError, zipfile.BadZipFile) as exc:
        print(f"PLAY PROMOTION BLOCKED: {exc}", file=sys.stderr)
        return 1
    return 0

if __name__ == "__main__":
    sys.exit(main())
