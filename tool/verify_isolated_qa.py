#!/usr/bin/env python3
"""Release gate for an isolated, disposable phone QA build. Never promotes to Play."""
import argparse
import hashlib
import json
import re
from pathlib import Path
import zipfile
from stage_isolated_phone_qa import qa_id

APK = "Planner-QA-DO-NOT-UPLOAD.apk"

def require(value, why):
    if not value:
        raise ValueError(why)

def read(root, name):
    return json.loads((root/name).read_text())

def verify_build(root, source, run):
    ident = read(root, "qa-identity.json")
    package = qa_id(run)
    require(ident["source"] == source and ident["runId"] == run and ident["package"] == package,
            "Invalid source/run/isolated package provenance")
    audit = read(root, "audit.json")
    require(audit["status"] == "passed" and audit["package"] == package, "Strict bundle audit failed")
    require(audit["minSdk"] == 26 and audit["targetSdk"] >= 36, "SDK floor changed")
    badging=(root/"apk-badging.txt").read_text()
    name=re.search(r"^package: name='([^']+)' versionCode='([^']+)' versionName='([^']+)'",badging,re.M)
    require(name and name.groups() == (package, "5", "1.0.0"), "Wrong delivered APK identity")
    require("application-debuggable" not in badging, "Debuggable APK")
    require("application-label:'Planner QA'" in badging, "QA launcher label missing")
    require(all(abi in badging for abi in ("arm64-v8a", "armeabi-v7a", "x86_64")), "Missing supported ABI")
    apk=root/APK
    with zipfile.ZipFile(apk) as z:
        require(z.testzip() is None, "Invalid APK archive")
        require(all("lib/"+abi+"/libapp.so" in z.namelist() for abi in ("arm64-v8a","armeabi-v7a","x86_64")), "Native library absent")
    sha=hashlib.sha256(apk.read_bytes()).hexdigest()
    checks=(root/"SHA256SUMS").read_text()
    require(any(l.split() == [sha,APK] for l in checks.splitlines()), "APK SHA mismatch")
    cert=(root/"signing-cert-sha256.txt").read_text().strip().lower()
    sign=(root/"apksigner.txt").read_text()
    certs=re.findall(r"certificate SHA-256 digest: ([a-fA-F0-9]{64})",sign)
    require(len(certs)==1 and certs[0].lower()==cert, " APK signing certificate mismatch")
    require("Verification successful" in (root/"zipalign.txt").read_text(), "Missing aligned APK verification")
    return {"status":"build-verified", "package":package, "source":source, "runId":run,
            "versionName":"1.0.0","versionCode":5,"apkSha256":sha,
            "apkBytes":apk.stat().st_size,"signingCertificateSha256":cert,
            "classification":"ISOLATED QA ONLY; DO NOT UPLOAD; NOT PRODUCTION"}

def verify_runtime(record, sha, page, api):
    require(record["status"]=="passed" and record["apkSha256"]==sha and record["pageSize"]==page and record["api"]==api
            and all(record.get(k) is True for k in ("taskCompletionPersisted","runAsRejected","externalToggleDidNotChangeTask")),
            "Wrong or unsuccessful exact-APK runtime result")

def main():
    p=argparse.ArgumentParser()
    p.add_argument("mode",choices=["build","final"])
    p.add_argument("root",type=Path)
    p.add_argument("source")
    p.add_argument("run")
    p.add_argument("runtime",type=Path,nargs="*")
    a=p.parse_args()
    r=verify_build(a.root,a.source,a.run)
    if a.mode=="final":
        require(len(a.runtime)==2,"Need both runtime profiles")
        for d,page,api in zip(a.runtime,(4096,16384),(36,35)):
            verify_runtime(read(d,"result.json"),r["apkSha256"],page,api)
        r["status"]="verified-for-controlled-physical-qa"
        r["runtimeProfiles"]=[{"api":36,"pageSize":4096},{"api":35,"pageSize":16384}]
    (a.root/"verification.json").write_text(json.dumps(r,indent=2)+"\n")
    print(json.dumps(r,indent=2))

if __name__=="__main__":
    main()
