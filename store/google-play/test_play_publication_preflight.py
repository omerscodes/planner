"""Synthetic fixtures only: no real contact, server access or signing material."""
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from play_publication_preflight import preflight, ROOT, url_valid

class PublicationPreflightTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.files = {
            "store/LISTING.md": "| Play field | Value |\n| Developer name | Fixture Studio |\n| Support email | support@qa-fixtures.planner-fixture.org |\n| Privacy-policy URL | https://qa-fixtures.planner-fixture.org/privacy |\n",
            "store/PRIVACY_POLICY.md": "# Privacy policy for Planner\nDeveloper: Fixture Studio\nContact: support@qa-fixtures.planner-fixture.org\nSupport handling: test fixture only.\n",
            "store/google-play/privacy-policy.html": "<title>Planner privacy policy</title><p>Fixture Studio</p><p>support@qa-fixtures.planner-fixture.org</p>",
            "lib/legal.dart": "const copyrightHolder = 'Fixture Owner';\nconst privacyContact = 'support@qa-fixtures.planner-fixture.org';\n",
            "LICENSE": "Copyright Fixture Owner\n",
        }
        for name, text in self.files.items():
            self.write(name, text)

    def write(self, name, text):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def replace(self, name, old, new):
        self.assertIn(old, self.files[name])
        self.write(name, self.files[name].replace(old, new))

    def test_consistent_fixture_passes(self):
        self.assertEqual(preflight(self.root), [])

    def test_unapproved_developer_blocked(self):
        for draft in ("**OWNER TO PROVIDE PUBLIC CONTACT**", "TBD", "[developer]"):
            with self.subTest(draft=draft):
                self.replace("store/LISTING.md", "Fixture Studio", draft)
                self.assertTrue(any("Developer name" in e for e in preflight(self.root)))

    def test_blank_and_mismatched_in_app_contact(self):
        for value in ("", "different@qa-fixtures.planner-fixture.org"):
            with self.subTest(value=value):
                self.replace("lib/legal.dart", "support@qa-fixtures.planner-fixture.org", value)
                self.assertTrue(any("privacyContact" in e for e in preflight(self.root)))

    def test_draft_html_blocked_even_when_markdown_final(self):
        self.replace("store/google-play/privacy-policy.html", "<title>", "<aside>Draft for owner review.</aside><title>")
        self.assertTrue(any("privacy-policy.html still" in e for e in preflight(self.root)))

    def test_html_contact_comment_is_not_visible_policy(self):
        self.replace("store/google-play/privacy-policy.html", "<p>support@qa-fixtures.planner-fixture.org</p>", "<!-- support@qa-fixtures.planner-fixture.org -->")
        self.assertTrue(any("privacy-policy.html does not contain" in e for e in preflight(self.root)))

    def test_html_placeholder_developer(self):
        self.replace("store/google-play/privacy-policy.html", "Fixture Studio", "[DEVELOPER NAME — OWNER TO CONFIRM]")
        self.assertTrue(any("privacy-policy.html still" in e for e in preflight(self.root)))

    def test_markdown_unresolved_support_handling(self):
        self.replace("store/PRIVACY_POLICY.md", "Support handling: test fixture only.", "the developer must confirm the handling of support messages")
        self.assertTrue(any("PRIVACY_POLICY.md still" in e for e in preflight(self.root)))

    def test_policy_contact_mismatch(self):
        self.replace("store/PRIVACY_POLICY.md", "support@qa-fixtures.planner-fixture.org", "other@qa-fixtures.planner-fixture.org")
        self.assertTrue(any("PRIVACY_POLICY.md does not contain" in e for e in preflight(self.root)))

    def test_address_substring_is_not_a_match(self):
        self.replace("store/PRIVACY_POLICY.md", "support@qa-fixtures.planner-fixture.org", "other-support@qa-fixtures.planner-fixture.org")
        self.assertTrue(any("PRIVACY_POLICY.md does not contain" in e for e in preflight(self.root)))

    def test_copyright_mismatch(self):
        self.replace("LICENSE", "Fixture Owner", "Another Owner")
        self.assertTrue(any("copyright holder" in e for e in preflight(self.root)))

    def test_listing_duplicate_field(self):
        self.write("store/LISTING.md", self.files["store/LISTING.md"] + "| Support email | another@qa-fixtures.planner-fixture.org |\n")
        self.assertTrue(any("Support email" in e for e in preflight(self.root)))

    def test_invalid_support_examples(self):
        for invalid in ("test@example.com", "support@localhost", "not-an-address", "support@x.invalid"):
            with self.subTest(invalid=invalid):
                self.replace("store/LISTING.md", "support@qa-fixtures.planner-fixture.org", invalid)
                self.assertTrue(any("Support email" in e for e in preflight(self.root)))

    def test_public_url_policy(self):
        for invalid in ("", "http://qa-fixtures.planner-fixture.org/privacy",
                        "https://example.com/privacy", "https://127.0.0.1/privacy",
                        "https://host.local/privacy", "https://user:secret@qa-fixtures.planner-fixture.org/privacy",
                        "https://qa-fixtures.planner-fixture.org/privacy.pdf",
                        "https://qa-fixtures.planner-fixture.org/privacy?token=secret"):
            with self.subTest(invalid=invalid):
                self.assertFalse(url_valid(invalid))
        self.assertTrue(url_valid("https://qa-fixtures.planner-fixture.org/privacy"))

    def test_direct_upload_wrapper_blocks_draft_before_credentials(self):
        self.replace("store/google-play/privacy-policy.html", "<title>", "<aside>Draft for owner review.</aside><title>")
        for rel in ("tool/android_release.sh", "store/google-play/play_publication_preflight.py"):
            dst = self.root / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / rel, dst)
        out = self.root / "out"
        result = subprocess.run(["bash", str(self.root / "tool/android_release.sh"), "upload", str(self.root), str(out)],
                                env={"PATH": os.environ["PATH"]}, capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 1)
        self.assertIn("BLOCKED: public policy/identity materials are incomplete.", result.stderr)
        self.assertNotIn("Expected upload certificate fingerprint", result.stderr)
        self.assertEqual(list(out.iterdir()), [])

    def test_approved_direct_upload_still_blocked(self):
        for rel in ("tool/android_release.sh", "store/google-play/play_publication_preflight.py"):
            dst = self.root / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / rel, dst)
        out = self.root / "approved-out"
        result = subprocess.run(["bash", str(self.root / "tool/android_release.sh"), "upload", str(self.root), str(out)],
                                env={"PATH": os.environ["PATH"]}, capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 1)
        self.assertIn("direct upload signing disabled", result.stderr)
        self.assertEqual(list(out.iterdir()), [])

    def test_missing_file(self):
        (self.root / "store/PRIVACY_POLICY.md").unlink()
        self.assertTrue(any("Missing/unreadable" in e for e in preflight(self.root)))

if __name__ == "__main__":
    unittest.main()
