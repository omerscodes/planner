"""No Play account, production key or real app signing: use synthetic fixtures."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import warnings
import zipfile

import play_promotion as p

class PromotionLogic(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        (self.root / "pubspec.yaml").write_text("name: fixture\nversion: 1.0.0+5\n")

    def zip(self, name, rows):
        path = self.root / name
        with zipfile.ZipFile(path, "w") as z:
            for key, content in rows:
                z.writestr(key, content)
        return path

    def test_version_above_confirmed_floor(self):
        self.assertEqual(p.check_version(self.root, "5", "4"), ("1.0.0", 5))
        self.assertEqual(p.check_version(self.root, "5", "0"), ("1.0.0", 5))

    def test_refuses_reused_or_missing_version(self):
        for expected, highest in (("5", "5"), ("5", "6"), ("", "0"), ("4", "0"),
                                  ("5", ""), ("5", "-1"), ("5", "unknown")):
            with self.subTest(expected=expected, highest=highest), self.assertRaises(ValueError):
                p.check_version(self.root, expected, highest)

    def test_version_max_and_duplicate(self):
        for value in ("1.0.0+0", "1.0.0+2100000001", "1.0.0+5\nversion: 1.0.0+6"):
            (self.root / "pubspec.yaml").write_text("version: " + value + "\n")
            with self.assertRaises(ValueError):
                p.version(self.root)

    def test_fingerprint_normalization_and_validation(self):
        self.assertEqual(p.fingerprint("aa:" * 31 + "aa"), "AA" * 32)
        for s in ("", "00", "zz" * 32):
            with self.assertRaises(ValueError):
                p.fingerprint(s)

    def test_signature_removal_preserves_nested_metadata(self):
        start = self.zip("test.jar", [("base/dex/classes.dex", b"fake-only"),
              ("META-INF/PLANNER.SF", b"fixture signature"), ("META-INF/PLANNER.RSA", b"fixture cert"),
              ("META-INF/MANIFEST.MF", b"fixture manifest"), ("META-INF/nested/payload.SF", b"retain")])
        end = self.root / "unsigned.jar"
        before = p.strip_signature(start, end)
        self.assertEqual(p.payload(end), before)
        self.assertEqual(set(before), {"base/dex/classes.dex", "META-INF/nested/payload.SF"})
        with zipfile.ZipFile(end) as z:
            self.assertFalse(any(p.signature(n) for n in z.namelist()))
        with self.assertRaises(FileExistsError):
            p.strip_signature(start, end)

    def test_byte_change_detected(self):
        a = self.zip("a.jar", [("content", b"A")])
        b = self.zip("b.jar", [("content", b"B")])
        self.assertNotEqual(p.payload_hash(p.payload(a)), p.payload_hash(p.payload(b)))

    def test_duplicate_and_case_ambiguous_entries_rejected(self):
        for pair in ("content", "CONTENT"):
            with warnings.catch_warnings():
                warnings.simplefilter("ignore")
                x = self.zip("bad.jar", [("content", b"a"), (pair, b"b")])
            with self.assertRaises(ValueError):
                p.payload(x)

    def test_unsafe_zip_entry_rejected(self):
        for name in ("../escape", "/root", "base/../../x", "base\\x"):
            with self.subTest(name=name):
                x = self.zip("bad.jar", [(name, b"non-app fixture")])
                with self.assertRaises(ValueError):
                    p.payload(x)

    def test_protected_workflow_refuses_public_repository(self):
        workflow = (p.ROOT / ".github/workflows/android-release.yml").read_text()
        self.assertIn("github.event.repository.private == true", workflow)
        line = next(line.strip() for line in workflow.splitlines()
                    if 'test "$REPOSITORY_PRIVATE" = "true"' in line)
        blocked = subprocess.run(["bash", "-c", line], env={"REPOSITORY_PRIVATE":"false"},
                                 capture_output=True, text=True)
        self.assertEqual(blocked.returncode, 1)
        self.assertIn("BLOCKED", blocked.stdout)
        allowed = subprocess.run(["bash", "-c", line], env={"REPOSITORY_PRIVATE":"true"},
                                 capture_output=True, text=True)
        self.assertEqual(allowed.returncode, 0)
        before = workflow.index("Verify live repository visibility before signing (no upload key)")
        signing = workflow.index("Sign only the already-tested bundle payload (no build or network)")
        after = workflow.index("Verify live repository visibility before artifact delivery")
        delivery = workflow.index("name: planner-play-upload-bundle")
        self.assertTrue(before < signing < after < delivery)

    def test_wrong_bundletool_digest_rejected(self):
        f = self.root / "fake.jar"
        f.write_bytes(b"not bundletool")
        with self.assertRaises(ValueError):
            p.exact_bundletool(f)

    def fixture_evidence(self):
        qa = self.root / "qa"; qa.mkdir()
        r4 = self.root / "r4"; r4.mkdir()
        r16 = self.root / "r16"; r16.mkdir()
        sec = self.root / "security"; sec.mkdir()
        aab = qa / (p.QA + ".aab")
        with zipfile.ZipFile(aab, "w") as z:
            z.writestr("fixture-not-app", "synthetic")
        apk = qa / (p.QA + ".apk")
        apk.write_bytes(b"synthetic APK stub")
        source, run = "a" * 40, "1234"
        (self.root / "pubspec.lock").write_text("packages: {}\n")
        shutil.copyfile(self.root / "pubspec.lock", qa / "pubspec.lock")
        a, b = p.sha(aab), p.sha(apk)
        cert = "C" * 64
        p.write_json(qa / "qa-provenance.json", {
            "format":1,"mode":"qa-not-for-play","sourceSha":source,"runId":run,"package":p.PACKAGE,
            "versionName":"1.0.0","versionCode":5,"aabSha256":a,"apkSha256":b,
            "lockSha256":p.sha(qa / "pubspec.lock"),"payloadSha256":p.payload_hash(p.payload(aab))})
        (qa / "SHA256SUMS").write_text(f"{a}  {aab.name}\n{b}  {apk.name}\n")
        p.write_json(qa / "audit.json", {"status":"passed","bundleSha256":a,"package":p.PACKAGE,
           "versionName":"1.0.0","versionCode":5,"minSdk":26,"targetSdk":36,"debuggable":False,
           "backupDisabled":True,"cleartextDisabled":True})
        p.write_json(qa / "license-audit.json", {"status":"passed","archives":[
           {"file":aab.name,"sha256":a},{"file":apk.name,"sha256":b}]})
        for path, api, page in ((r4,36,4096),(r16,35,16384)):
            p.write_json(path / "result.json", {"status":"passed","apkSha256":b,"api":api,"pageSize":page,
                "expectedPageSize":page,"taskCompletionPersisted":True,"runAsRejected":True,
                "externalToggleDidNotChangeTask":True})
        p.write_json(sec / "dependency-audit.json", {"status":"no-known-matches","advisories":[],
                     "inventory":[{"ecosystem":"Maven","name":"fixture:module","version":"1"}]})
        for f in ("source-secret-scan.txt", "history-secret-scan.txt"):
            (sec/f).write_text("fixture only")
        (qa / "signing-cert-sha256.txt").write_text(cert)
        (qa / "apksigner.txt").write_text("CN=Planner QA ONLY\ncertificate SHA-256 digest: " + cert.lower())
        return qa, r4, r16, sec, source, run, "1.0.0", 5

    def verify_fixture(self, args):
        rows = [{"ecosystem":"Maven","name":"fixture:module","version":"1"}]
        with patch.object(p,"pub_inventory",return_value=[]), patch.object(p,"maven_inventory",return_value=rows), \
             patch.object(p,"verify_source",return_value=({},b"")), patch.object(p,"verify_archive"):
            return p.verify_evidence(self.root, *args)

    def test_consistent_evidence(self):
        record, cert = self.verify_fixture(self.fixture_evidence())
        self.assertEqual(record["runId"],"1234")
        self.assertEqual(cert,"C"*64)

    def test_wrong_source_or_run(self):
        a = list(self.fixture_evidence())
        for index, wrong in ((4,"b"*40),(5,"9999")):
            b = a.copy(); b[index] = wrong
            with self.assertRaisesRegex(ValueError, "provenance"):
                self.verify_fixture(b)

    def test_tampered_bundle(self):
        a = self.fixture_evidence()
        with zipfile.ZipFile(a[0]/(p.QA+".aab"),"a") as z:
            z.writestr("extra", "tampered")
        with self.assertRaisesRegex(ValueError,"provenance"):
            self.verify_fixture(a)

    def test_tampered_lock(self):
        a = self.fixture_evidence()
        (a[0]/"pubspec.lock").write_text("different")
        with self.assertRaisesRegex(ValueError,"dependency lock"):
            self.verify_fixture(a)

    def test_debug_bundle_audit_blocks(self):
        a = self.fixture_evidence()
        r = p.read_json(a[0]/"audit.json"); r["debuggable"] = True
        p.write_json(a[0]/"audit.json",r)
        with self.assertRaisesRegex(ValueError,"technical audit"):
            self.verify_fixture(a)

    def test_wrong_runtime_hash_or_missing_page(self):
        a = self.fixture_evidence()
        r = p.read_json(a[2]/"result.json"); r["apkSha256"] = "0"*64
        p.write_json(a[2]/"result.json",r)
        with self.assertRaisesRegex(ValueError,"runtime"):
            self.verify_fixture(a)

    def test_failed_or_mismatched_security_scan(self):
        a = self.fixture_evidence()
        r = p.read_json(a[3]/"dependency-audit.json"); r["inventory"][0]["version"]="2"
        p.write_json(a[3]/"dependency-audit.json",r)
        with self.assertRaisesRegex(ValueError,"Security scan"):
            self.verify_fixture(a)

    def test_missing_license_coverage(self):
        a = self.fixture_evidence()
        r = p.read_json(a[0]/"license-audit.json"); r["archives"].pop()
        p.write_json(a[0]/"license-audit.json",r)
        with self.assertRaisesRegex(ValueError,"license audit"):
            self.verify_fixture(a)

class SyntheticJavaSigning(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Real JDK keytool and JarSigner, but **only non-app synthetic ZIPs**.
        cls.tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.tmp.cleanup)
        cls.root = Path(cls.tmp.name)
        cls.script = p.ROOT / "tool/BundleSigner.java"
        cls.password = os.urandom(24).hex()
        cls.env = {"PATH":os.environ["PATH"],"PLANNER_SIGNING_STORE_PASSWORD":cls.password,
                   "PLANNER_SIGNING_KEY_PASSWORD":cls.password}
        cls.unsigned = cls.root / "NON-APP-FIXTURE.zip"
        with zipfile.ZipFile(cls.unsigned, "w") as z:
            z.writestr("test.txt", "not app code")
            z.writestr("META-INF/nested/file.SF", b"nested data")
        cls.upload_key, cls.upload_sha = cls.make_key("fixture-upload", "CN=Synthetic Test Only", 400)
        cls.qa_key, cls.qa_sha = cls.make_key("planner-qa", "CN=Planner QA ONLY", 30)
        cls.qa = cls.root / "QA-SYNTHETIC.jar"
        # JDK's jarsigner tool module works in the local JRE image too.
        subprocess.run(["java","-m","jdk.jartool/sun.security.tools.jarsigner.Main",
            "-keystore",str(cls.qa_key),"-storepass:env","PLANNER_SIGNING_STORE_PASSWORD",
            "-keypass:env","PLANNER_SIGNING_KEY_PASSWORD","-signedjar",str(cls.qa),
            str(cls.unsigned),"planner-qa"],env=cls.env,check=True,capture_output=True)

    @classmethod
    def make_key(cls, alias, dname, validity):
        key = cls.root/(alias+".p12")
        subprocess.run(["keytool","-genkeypair","-keystore",str(key),"-storetype","PKCS12",
            "-alias",alias,"-storepass:env","PLANNER_SIGNING_STORE_PASSWORD",
            "-keypass:env","PLANNER_SIGNING_KEY_PASSWORD","-keyalg","RSA","-keysize","2048",
            "-validity",str(validity),"-dname",dname],env=cls.env,check=True,capture_output=True)
        cert = subprocess.check_output(["keytool","-exportcert","-keystore",str(key),
                     "-alias",alias,"-storepass:env","PLANNER_SIGNING_STORE_PASSWORD"],env=cls.env)
        import hashlib
        return key,hashlib.sha256(cert).hexdigest().upper()

    def invoke(self, *args, env=None):
        return subprocess.run(["java",str(self.script),*map(str,args)],
                              env=env or self.env,capture_output=True,text=True,timeout=30)

    def sign(self, src, dest, key=None, alias="fixture-upload", fp=None, qa=None):
        env = {**self.env,"PLANNER_SIGNING_KEYSTORE":str(key or self.upload_key),"PLANNER_SIGNING_KEY_ALIAS":alias}
        return self.invoke("sign",src,dest,fp or self.upload_sha,qa or self.qa_sha,env=env)

    def test_actual_fixture_signature_promotion_and_payload_equality(self):
        self.assertEqual(self.invoke("verify",self.qa,self.qa_sha,"qa").returncode,0)
        unsigned = self.root/"stripped-fixture.jar"
        p.strip_signature(self.qa,unsigned)
        signed = self.root/"SIGNED-NON-APP-FIXTURE.jar"
        r=self.sign(unsigned,signed)
        self.assertEqual(r.returncode,0,r.stderr)
        self.assertEqual(self.invoke("verify",signed,self.upload_sha,"upload").returncode,0)
        self.assertEqual(p.payload(self.qa),p.payload(signed))
        self.assertNotEqual(p.sha(self.qa),p.sha(signed))
        self.assertNotIn(self.password,r.stdout+r.stderr)

    def test_qa_key_even_with_known_fingerprint_rejected(self):
        dest=self.root/"forbidden-fixture.jar"
        r=self.sign(self.unsigned,dest,self.qa_key,"planner-qa",self.qa_sha,"0"*64)
        self.assertNotEqual(r.returncode,0)
        self.assertFalse(dest.exists())

    def test_wrong_expected_fingerprint_rejected(self):
        dest=self.root/"wrong-fingerprint.jar"
        self.assertNotEqual(self.sign(self.unsigned,dest,fp="1"*64).returncode,0)
        self.assertFalse(dest.exists())

    def test_previous_qa_fingerprint_rejected(self):
        dest=self.root/"same-fingerprint.jar"
        self.assertNotEqual(self.sign(self.unsigned,dest,qa=self.upload_sha).returncode,0)
        self.assertFalse(dest.exists())

    def test_signing_signed_input_rejected(self):
        dest=self.root/"signed-input-forbidden.jar"
        self.assertNotEqual(self.sign(self.qa,dest).returncode,0)
        self.assertFalse(dest.exists())

    def test_unsigned_appended_entry_rejected(self):
        path=self.root/"tampered-fixture.jar"
        shutil.copyfile(self.qa,path)
        with zipfile.ZipFile(path,"a") as z:
            z.writestr("rogue",b"unsigned")
        self.assertNotEqual(self.invoke("verify",path,self.qa_sha,"qa").returncode,0)

    def test_qa_cannot_verify_as_upload(self):
        self.assertNotEqual(self.invoke("verify",self.qa,self.qa_sha,"upload").returncode,0)

if __name__ == "__main__":
    unittest.main()
