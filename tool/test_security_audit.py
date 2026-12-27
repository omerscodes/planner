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

    def test_malformed_osv_response_fails_closed(self):
        rows = [{"ecosystem": "Pub", "name": "demo", "version": "1.0"}]
        for result in (None, {"error": "offline"}, {"unknown": []}, {"vulns": {}},
                       {"vulns": [None]}, {"vulns": [{"id": ""}]}, {"next_page_token": 7}):
            with self.subTest(result=result), self.assertRaises(ValueError):
                query_all(rows, lambda _: {"results": [result]})
        self.assertEqual(query_all(rows, lambda _: {"results": [{}]}), [])

    def test_reviewed_inventory_matches_lock_and_has_no_duplicates(self):
        import json
        from security_audit import reviewed_inventory
        lock = ROOT / "pubspec.lock"
        reviewed = json.loads((ROOT / "docs/ANDROID_DEPENDENCY_INVENTORY.json").read_text())
        rows = reviewed_inventory(lock, reviewed)
        self.assertEqual(sum(r["ecosystem"] == "Maven" for r in rows), len(reviewed["maven"]))
        for bad in (dict(reviewed, pubLockSha256="0"*64),
                    dict(reviewed, maven=reviewed["maven"]+[reviewed["maven"][0]]),
                    dict(reviewed, pub=reviewed["pub"][1:])):
            with self.assertRaises(ValueError):
                reviewed_inventory(lock, bad)
