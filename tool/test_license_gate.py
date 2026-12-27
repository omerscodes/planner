import gzip
import json
import pathlib
import tempfile
import unittest
import zipfile

from license_gate import ASSET, INVENTORY, sha, verify_source, verify_archive


class LicenseGateTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.lock = self.root / "pubspec.lock"
        self.lock.write_text("locked dependencies")
        self.maven = self.root / "maven.json"
        self.graph = [{"name": "androidx.core:core", "version": "1.0", "ecosystem": "Maven"}]
        self.maven.write_text(json.dumps(self.graph))
        self.sdk = self.root / "sdk.json"
        self.sdk.write_text(json.dumps({"frameworkRevision": "pinned"}))
        self.asset = self.root / ASSET
        self.asset.parent.mkdir(parents=True)
        self.license = json.dumps({"format": 1, "entries": [{
            "packages": ["AndroidX fake", "androidx.core:core 1.0",
                         "Material Icons font (Google LLC)", "Material Design star vector (Google)"],
            "text": "A full fixture license text for test purposes, not distributed."}]}).encode()
        self.asset.write_bytes(self.license)
        self.inventory = self.root / INVENTORY
        self.inventory.parent.mkdir()
        self.inventory.write_text(json.dumps({
            "pub": [], "pubLockSha256": sha(self.lock.read_bytes()),
            "maven": [{**self.graph[0], "noticeLocation": "supplement"}],
            "supplementSha256": sha(self.license),
            "flutterSdk": {"frameworkRevision": "pinned"},
            "requiredFlutterNoticeNames": ["flutter", "dart", "path"]}))
        self.reviewed = json.loads(self.inventory.read_text())

    def verify(self):
        return verify_source(self.root, self.lock, self.maven, self.sdk)

    def archive(self, *, missing=False, extra=False, template=False):
        p = self.root / "release.aab"
        with zipfile.ZipFile(p, "w") as z:
            if not missing:
                z.writestr("base/assets/flutter_assets/" + ASSET, self.license)
            z.writestr("base/assets/flutter_assets/NOTICES.Z",
                       gzip.compress(("flutter\n\nlicense\n" + "-" * 80 +
                                      "\ndart\npath\n\nlicense").encode()))
            z.writestr("base/assets/flutter_assets/fonts/MaterialIcons-Regular.otf", b"font")
            z.writestr("base/lib/x/libapp.so", b"app")
            z.writestr("base/lib/x/libflutter.so", b"engine")
            z.writestr("base/res/mipmap-anydpi-v26/ic_launcher.xml", b"planner icon")
            if extra:
                z.writestr("base/lib/x/libunexpected.so", b"unknown")
            if template:
                z.writestr("base/res/mipmap-mdpi/ic_launcher.png", b"template")
        return p

    def test_reviewed_graph_and_archives_pass(self):
        self.assertEqual(self.verify()[1], self.license)
        self.assertEqual(verify_archive(self.archive(), self.reviewed, self.license)
                         ["automaticNoticeSections"], 2)

    def test_graph_change_fails(self):
        self.graph[0]["version"] = "2.0"
        self.maven.write_text(json.dumps(self.graph))
        with self.assertRaisesRegex(ValueError, "Maven graph changed"):
            self.verify()

    def test_lock_change_fails(self):
        self.lock.write_text("new lock")
        with self.assertRaisesRegex(ValueError, "Pub lock changed"):
            self.verify()

    def test_asset_change_fails(self):
        self.asset.write_text("{}")
        with self.assertRaisesRegex(ValueError, "license bytes"):
            self.verify()

    def test_sdk_change_fails(self):
        self.sdk.write_text('{"frameworkRevision":"different"}')
        with self.assertRaisesRegex(ValueError, "revision changed"):
            self.verify()

    def test_missing_packaged_notice_fails(self):
        with self.assertRaises(KeyError):
            verify_archive(self.archive(missing=True), self.reviewed, self.license)

    def test_unreviewed_native_library_and_template_fail(self):
        with self.assertRaisesRegex(ValueError, "Unexpected native library"):
            verify_archive(self.archive(extra=True), self.reviewed, self.license)
        with self.assertRaisesRegex(ValueError, "template launcher"):
            verify_archive(self.archive(template=True), self.reviewed, self.license)
