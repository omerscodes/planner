import json
import pathlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from ci_scope import classify, changed_paths
from ci_evidence import flutter_results, native_results, sdk_identity
from ci_baseline import candidate_ids, eligible, resolve

ROOT = pathlib.Path(__file__).resolve().parents[1]


class ScopeTests(unittest.TestCase):
    def test_docs_only_and_ios_only(self):
        self.assertFalse(classify(["README.md", "docs/releases/rc1.json"])["android"])
        self.assertFalse(classify(["docs/guide.md"])["swift"])
        self.assertFalse(classify(["ios/Shared/PlannerState.swift"])["android"])
        self.assertTrue(classify(["ios/Shared/PlannerState.swift"])["swift"])

    def test_android_and_uncertain_changes(self):
        for path in ("lib/db.dart", "android/app/src/main/AndroidManifest.xml", "tool/security_audit.py",
                     "pubspec.lock", "test/edge_case_test.dart", "docs/ANDROID_DEPENDENCY_INVENTORY.json",
                     "store/LISTING.md", ".github/workflows/ci.yml", "new-path"):
            with self.subTest(path=path):
                self.assertTrue(classify([path])["android"])
        self.assertTrue(classify(None)["android"])
        self.assertTrue(classify([])["swift"])
        self.assertFalse(classify(["lib/main.dart"])["swift"])

    def test_git_rename_and_actual_checkout(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            def git(*args):
                return subprocess.check_output(["git", "-C", tmp, *args], stderr=subprocess.STDOUT)
            git("init", "-q")
            git("config", "user.name", "CI fixture")
            git("config", "user.email", "fixture@example.invalid")
            (root / "lib").mkdir()
            (root / "docs").mkdir()
            (root / "lib/task.dart").write_text("fixture")
            git("add", ".")
            git("commit", "-qm", "base")
            base = git("rev-parse", "HEAD").decode().strip()
            git("mv", "lib/task.dart", "docs/task.md")
            git("commit", "-qm", "rename")
            head = git("rev-parse", "HEAD").decode().strip()
            with patch("ci_scope.git", side_effect=git):
                paths = changed_paths("pull_request", {"pull_request": {"base": {"sha": base}}}, head)
                self.assertEqual(set(paths), {"lib/task.dart", "docs/task.md"})
                self.assertTrue(classify(paths)["android"])
                self.assertEqual(paths, changed_paths("push", {"before": base}, head))
                with self.assertRaises(ValueError):
                    changed_paths("push", {"before": base}, base)


class EvidenceTests(unittest.TestCase):
    def test_flutter_success_and_failure_modes(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "results.jsonl"
            result = [{"type": "testStart", "test": {"id": i}} for i in range(144)]
            result += [{"type": "testDone", "testID": i, "result": "success",
                        "hidden": i == 0, "skipped": False} for i in range(144)]
            result.insert(5, [{"event": "test.startedProcess", "params": {"vmServiceUri": None}}])
            result += [{"type": "done", "success": True}]
            def run(events):
                path.write_text("\n".join(json.dumps(e) for e in events))
                return flutter_results(path)
            self.assertEqual(run(result), 143)
            for bad in (result[:-1], result[:-2]+result[-1:],
                        result[:-2]+[dict(result[-2], skipped=True)]+result[-1:],
                        result[:-2]+[dict(result[-2], result="failure")]+result[-1:],
                        result[:-2]+[dict(result[-2], hidden=True)]+result[-1:],
                        result[:-1]+[{"type": "done", "success": None}],
                        result+[result[-2]],
                        [[{"event": "unexpected", "params": {}}]]+result,
                        result[:-1]+[{"type": "error"}]+result[-1:]):
                with self.subTest(case=len(bad)), self.assertRaises(ValueError):
                    run(bad)

    def test_native_complete_and_failure_modes(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            source, reports = root/"source", root/"reports"
            source.mkdir(); reports.mkdir()
            (source/"Test.kt").write_text("@Test\nfun test() {}\n"*34)
            cases = "".join(f'<testcase classname="Example" name="task{i}" />' for i in range(34))
            report = reports/"TEST-fixture.xml"
            raw = f'<testsuite tests="34" failures="0" errors="0" skipped="0">{cases}</testsuite>'
            report.write_text(raw)
            self.assertEqual(native_results(reports, source), 34)
            for bad in (raw.replace('tests="34"', 'tests="33"'),
                        raw.replace('failures="0"', 'failures="1"'),
                        raw.replace('name="task1"', 'name="task0"'),
                        raw.replace('<testcase classname="Example" name="task1" />', '<testcase classname="Example" name="task1"><skipped/></testcase>'),
                        '<testsuite tests="0"/>'):
                report.write_text(bad)
                with self.assertRaises(ValueError):
                    native_results(reports, source)
            report.unlink()
            with self.assertRaises(ValueError):
                native_results(reports, source)

    def test_sdk_identity(self):
        inventory = json.loads((ROOT/"docs/ANDROID_DEPENDENCY_INVENTORY.json").read_text())
        sdk = dict(inventory["flutterSdk"])
        sdk_identity(sdk, inventory)
        for key in sdk:
            with self.subTest(key=key), self.assertRaises(ValueError):
                sdk_identity(dict(sdk, **{key: "unexpected"}), inventory)


class BaselineTests(unittest.TestCase):
    def test_eligible_only_complete_ancestor(self):
        sha, current = "a"*40, "b"*40
        run = {"head_sha": sha, "path": ".github/workflows/ci.yml", "event": "push", "status": "completed"}
        jobs = [{"name": "flutter", "conclusion": "success"}]
        artifacts = [{"name": "planner-debug-apk", "expired": False}]
        check = lambda r, j=jobs, a=artifacts, c=current, ancestor=lambda *_: True, exact=False: eligible(r,j,a,c,ancestor,exact)
        self.assertTrue(check(run))
        self.assertTrue(check(run, c=sha, exact=True))
        self.assertFalse(check(run, c=sha))
        self.assertFalse(check(run, exact=True))
        self.assertFalse(check(run, ancestor=lambda *_: False))
        self.assertFalse(check(dict(run, event="pull_request")))
        self.assertFalse(check(dict(run, path=".github/workflows/android-release.yml")))
        self.assertFalse(check(dict(run, status="in_progress")))
        self.assertFalse(check(run, j=[{"name": "flutter", "conclusion": "failure"}]))
        self.assertFalse(check(run, a=[{"name": "planner-debug-apk", "expired": True}]))
        self.assertFalse(check(run, a=[]))

    def test_no_baseline_is_failure(self):
        with patch.dict("os.environ", {"GITHUB_SHA": "b"*40, "GITHUB_RUN_ID": "10"}), \
             patch("ci_baseline.subprocess.check_output", return_value=b"b"*40), \
             patch("ci_baseline.api", return_value={"status": "in_progress"}):
            with self.assertRaisesRegex(ValueError, "No eligible"):
                resolve("11")


    def test_baseline_search_crosses_branch_and_page_boundaries(self):
        head, ancestor_sha = "b"*40, "a"*40
        # First page has 100 unrelated builds and no valid ancestor; second
        # page contains an eligible producer from another branch.
        def artifact(ident, sha, branch="other", expired=False):
            return {"created_at": f"2026-12-26T00:00:{ident % 60:02d}Z",
                    "expired": expired, "workflow_run":
                    {"id": ident, "head_sha": sha, "head_branch": branch}}
        pages = [
            {"artifacts": [artifact(i, "c"*40) for i in range(100)]},
            {"artifacts": [artifact(100, ancestor_sha, "feature/old"),
                           artifact(101, head), artifact(102, ancestor_sha, expired=True),
                           artifact(100, ancestor_sha), artifact(103, "bad-sha")]}
        ]
        with patch("ci_baseline.api", side_effect=pages) as api, \
             patch("ci_baseline.ancestor", side_effect=lambda old, new: old == ancestor_sha and new == head):
            ids = list(candidate_ids(head))
        self.assertEqual(ids, [100, 52034207763])
        self.assertIn("page=2", api.call_args_list[1].args[0])

    def test_exact_baseline_needs_explicit_producer(self):
        with patch.dict("os.environ", {"GITHUB_SHA":"b"*40, "GITHUB_RUN_ID":"10"}), \
             patch("ci_baseline.subprocess.check_output", return_value=b"b"*40):
            with self.assertRaisesRegex(ValueError, "explicit producer"):
                resolve(exact=True)


class BuildRetryTests(unittest.TestCase):
    def run_build(self, failures, message):
        # Stub Flutter and sleep; exercise the real shell script, including
        # exit status, argument preservation, and actual bounded retry count.
        import os
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root/"flutter").write_text(
                "#!/usr/bin/env bash\n"
                "n=$(cat \"$COUNT_FILE\" 2>/dev/null || echo 0)\n"
                "n=$((n+1)); echo $n > \"$COUNT_FILE\"\n"
                "printf '%s\\n' \"$*\" >> \"$ARGS_FILE\"\n"
                "if ((n<=FAILURES)); then printf '%s\\n' \"$FAIL_MESSAGE\"; exit 1; fi\n")
            (root/"sleep").write_text('#!/usr/bin/env bash\necho "$1" >> "$DELAY_FILE"\n')
            for name in ("flutter", "sleep"):
                (root/name).chmod(0o755)
            env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}",
                       COUNT_FILE=str(root/"count"), ARGS_FILE=str(root/"args"),
                       DELAY_FILE=str(root/"delays"), FAILURES=str(failures), FAIL_MESSAGE=message)
            result = subprocess.run(["bash", str(ROOT/"tool/android_build_retry.sh")],
                                    env=env, text=True, capture_output=True, timeout=10)
            delays = (root/"delays").read_text().splitlines() if (root/"delays").exists() else []
            return result, int((root/"count").read_text()), list(map(int, delays)), (root/"args").read_text().splitlines()

    def test_success_and_rate_limit_recovery(self):
        result, count, waits, args = self.run_build(2, "Received status code 429 from server: Too Many Requests")
        self.assertEqual(result.returncode, 0)
        self.assertEqual(count, 3)
        self.assertEqual(len(waits), 2)
        self.assertTrue(60 <= waits[0] <= 90 and 120 <= waits[1] <= 150)
        self.assertEqual(args, ["build apk --debug --no-pub"] * 3)
        result, count, waits, _ = self.run_build(0, "")
        self.assertEqual((result.returncode, count, waits), (0, 1, []))

    def test_persistent_network_failure_is_red(self):
        result, count, waits, _ = self.run_build(5, "Received status code 429 from server")
        self.assertEqual((result.returncode, count), (1, 4))
        self.assertEqual(len(waits), 3)
        self.assertTrue(240 <= waits[-1] <= 270)
        self.assertIn("persisted", result.stdout)

    def test_compiler_failure_is_not_retried(self):
        for message in ("Kotlin compilation error in MainActivity.kt:429", "Dart: missing method"):
            with self.subTest(message=message):
                result, count, waits, _ = self.run_build(5, message)
                self.assertEqual((result.returncode, count, waits), (1, 1, []))
