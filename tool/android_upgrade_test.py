#!/usr/bin/env python3
"""Verify a real in-place update on a disposable Android emulator.
Both APKs must be signed with the same ephemeral CI test key. Never use a production key."""
import pathlib
import re
import sqlite3
import tempfile
import sys
import time

# android_preview reads its output directory from sys.argv[1].
from android_preview import (
    OUT, PACKAGE, adb, completed_screen,
    launcher_widget_preview, hierarchy, tap_action,
    native_journal, snapshot_state, start_home, verify_reconciled, shot,
)

def database_state():
    # Only on the disposable debug emulator. Pause the process before copying
    # SQLite and WAL, read the real disk rather than trusting its UI cache.
    adb("shell", "am", "force-stop", PACKAGE)
    with tempfile.TemporaryDirectory() as tmp:
        folder = pathlib.Path(tmp)
        files = adb("shell", "run-as", PACKAGE, "ls", "-1", "databases").stdout.decode().splitlines()
        for name in ("planner.db", "planner.db-wal"):
            if name in files:
                (folder / name).write_bytes(adb("exec-out", "run-as", PACKAGE, "cat", "databases/" + name).stdout)
        path = folder / "planner.db"
        assert path.is_file() and path.read_bytes().startswith(b"SQLite format 3\0")
        with sqlite3.connect(path) as db:
            db.row_factory = sqlite3.Row
            assert db.execute("PRAGMA quick_check").fetchone()[0] == "ok"
            assert db.execute("PRAGMA user_version").fetchone()[0] == 4
            tasks = {r["id"]: dict(r) for r in db.execute("SELECT * FROM tasks")}
            categories = {r["id"]: dict(r) for r in db.execute("SELECT * FROM categories")}
            preferences = dict(db.execute("SELECT key, value FROM meta WHERE key NOT LIKE 'nativeAction_%'"))
    return tasks, categories, preferences


def widget_ids(stage):
    dump = adb("shell", "dumpsys", "appwidget").stdout.decode(errors="replace")
    (OUT / (stage + "-widgets.txt")).write_text(dump)
    ids = re.findall(r"\[\d+\] id=(\d+)\s*\n\s*host=.*(?:launcher|nexuslauncher)[^\n]*\n\s*provider=.*com\.planner\.app", dump, re.I)
    assert ids, "No bound real Planner widget"
    return set(ids)


old, new = map(pathlib.Path, sys.argv[2:4])
adb("install", str(old))
completed_screen()
# Native actions / app completion are observed from committed snapshot only.
for _ in range(30):
    before = snapshot_state()
    if next(t for t in before["tasks"] if t["id"] == "t_seed_1")["isDone"]:
        break
    time.sleep(.3)
else:
    raise RuntimeError("App completion not committed in baseline")
before_db, before_categories, before_prefs = database_state()
launcher_widget_preview(verify=False)
before_widget_ids = widget_ids("before-upgrade")
root = hierarchy()
action = tap_action(root, "chk2", "done", "t_seed_2")
assert action["done"] is True, "Expected an unacknowledged completion"
assert any(a["id"] == action["id"] for a in native_journal())
shot("before-upgrade")
adb("install", "-r", str(new))
# Opening Planner reconciles the previous build's unacknowledged action.
start_home()
verify_reconciled(action)
after = snapshot_state()
by_id = {t["id"]: t for t in after["tasks"]}
assert set(by_id) == {t["id"] for t in before["tasks"]}
assert by_id["t_seed_1"]["isDone"] and by_id["t_seed_2"]["isDone"]
def stable_categories(snapshot):
    return [{k: v for k, v in c.items() if k != "lastResetDay"} for c in snapshot["categories"]]
assert stable_categories(after) == stable_categories(before), "List metadata changed"
for t in before["tasks"]:
    assert (by_id[t["id"]]["title"], by_id[t["id"]]["categoryId"]) == (t["title"], t["categoryId"])
shot("after-upgrade")
assert widget_ids("after-upgrade") == before_widget_ids, "Launcher binding changed"
after_db, after_categories, after_prefs = database_state()
assert set(after_db) == set(before_db)
assert before_categories == after_categories
for ident, row in before_db.items():
    current = after_db[ident]
    if ident == action["taskId"]:
        assert current["revision"] == row["revision"] + 1
        assert current["isDone"] == 1
        ignored = {"revision", "updatedAt", "isDone"}
    else:
        ignored = set()
    assert {k: v for k, v in row.items() if k not in ignored} == {
        k: v for k, v in current.items() if k not in ignored}
for key, value in before_prefs.items():
    if key != "lastWrittenJson" and not key.startswith("lastReset_"):
        assert after_prefs.get(key) == value, "Persisted preference changed: " + key
assert not native_journal(), "Pending native action not acknowledged"
(OUT / "upgrade-result.txt").write_text(
    "In-place APK update: existing app completion, actual SQLite rows/metadata, bound launcher widget IDs and pending native widget action survived.\nBoth APKs use the disposable CI test certificate, not Play App Signing.\n")
print("In-place APK update preserved existing app state and pending native action.", flush=True)
