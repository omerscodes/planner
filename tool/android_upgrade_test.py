#!/usr/bin/env python3
"""Verify a real in-place update on a disposable Android emulator.
Both APKs must be signed with the same ephemeral CI test key. Never use a production key."""
import pathlib
import sys
import time

# android_preview reads its output directory from sys.argv[1].
from android_preview import (
    OUT, PACKAGE, adb, completed_screen,
    launcher_widget_preview, hierarchy, tap_action,
    native_journal, snapshot_state, start_home, verify_reconciled, shot,
)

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
launcher_widget_preview(verify=False)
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
(OUT / "upgrade-result.txt").write_text(
    "In-place APK update: existing app completion, all tasks/lists and pending native widget action survived.\n")
print("In-place APK update preserved existing app state and pending native action.", flush=True)
