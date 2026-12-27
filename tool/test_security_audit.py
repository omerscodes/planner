import pathlib
import unittest
from security_audit import check_backup_rules, pub_inventory, query_all

ROOT = pathlib.Path(__file__).resolve().parents[1]


class SecurityAuditTest(unittest.TestCase):
    def test_backup_exclusions(self):
        check_backup_rules(ROOT)

    def test_real_lockfile(self):
        rows = pub_inventory((ROOT / "pubspec.lock").read_text())
        self.assertGreater(len(rows), 20)
        self.assertTrue(any(r["name"] == "sqflite" for r in rows))
        self.assertTrue(all(r["ecosystem"] == "Pub" for r in rows))

    def test_no_unlocked_sources(self):
        raw = (ROOT / "pubspec.lock").read_text()
        with self.assertRaisesRegex(ValueError, "Unreviewed"):
            pub_inventory(raw.replace("source: hosted", "source: git", 1))
        with self.assertRaisesRegex(ValueError, "hash"):
            pub_inventory(raw.replace("sha256:", "unexpected:", 1))

    def test_advisory_and_pagination(self):
        rows = [{"ecosystem": "Pub", "name": "demo", "version": "1.0"}]
        def send(q):
            if q[0].get("page_token") == "two":
                return {"results": [{"vulns": [{"id": "OSV-2"}]}]}
            return {"results": [{"vulns": [{"id": "OSV-1"}], "next_page_token": "two"}]}
        self.assertEqual([f["advisory"] for f in query_all(rows, send)], ["OSV-1", "OSV-2"])
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            query_all(rows, lambda _: {"results": []})
        with self.assertRaisesRegex(ValueError, "Repeated"):
            query_all(rows, lambda _: {"results": [{"next_page_token": "loop"}]})
