import json
import pathlib
import shutil
import tempfile
import unittest
from stage_isolated_phone_qa import ROOTS, TOOLS, SUFFIXES, qa_id, transform, PRODUCTION
from verify_isolated_qa import verify_runtime

ROOT = pathlib.Path(__file__).resolve().parents[1]

class IsolationTest(unittest.TestCase):
    def test_never_uses_production_id(self):
        self.assertEqual(qa_id("12345"),"com.omerscodes.planner.qa.r12345")
        for bad in ("0","01","foo","1;echo","com.planner.app",""):
            with self.subTest(bad=bad),self.assertRaises(ValueError):
                qa_id(bad)

    def test_transform_matches_only_reviewed_package_and_launcher_label(self):
        with tempfile.TemporaryDirectory() as tmp:
            dest=pathlib.Path(tmp)
            for name in ROOTS:
                shutil.copytree(ROOT/name, dest/name)
            (dest/"tool").mkdir()
            for name in TOOLS:
                shutil.copy2(ROOT/"tool"/name, dest/"tool"/name)
            package=qa_id("12345")
            changes=transform(dest,package)
            self.assertGreater(len(changes),20)
            for item in changes:
                p=pathlib.Path(item["path"])
                self.assertIn(p.parts[0], (*ROOTS,"tool"))
                if p.parts[0] in ("android","lib","test","qa"):
                    old=(ROOT/p).read_bytes()
                    proposed=(dest/p).read_bytes()
                    self.assertEqual(proposed,old.replace(PRODUCTION.encode(),package.encode())
                        .replace(PRODUCTION.replace(".","/").encode(),package.replace(".","/").encode())
                        .replace(rb"com\.planner\.app",package.replace(".",r"\.").encode()))
            self.assertIn('android:label="Planner QA"',(dest/"tool/bootstrap_android.py").read_text())

    def test_runtime_cannot_pass_wrong_apk_or_missing_assertions(self):
        r={"status":"passed","apkSha256":"a"*64,"api":35,"pageSize":16384,
           "taskCompletionPersisted":True,"runAsRejected":True,"externalToggleDidNotChangeTask":True}
        verify_runtime(r,"a"*64,16384,35)
        for key,value in (("apkSha256","c"*64),("pageSize",4096),("api",36),
                          ("status","failed"),("runAsRejected",False),("taskCompletionPersisted",False)):
            with self.subTest(key=key),self.assertRaises(ValueError):
                verify_runtime(dict(r,**{key:value}),"a"*64,16384,35)
