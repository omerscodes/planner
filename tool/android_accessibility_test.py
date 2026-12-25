#!/usr/bin/env python3
"""Android UIAutomator accessibility-tree checks; disposable CI emulator only."""
import json
import pathlib
import re
import sys
import time

from android_release_runtime import (
    PACKAGE, ACTIVITY, ReleaseRuntime, adb, app_nodes, bounds, label,
    checkbox_for, find_label,
)

OUT = pathlib.Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
ui = ReleaseRuntime(OUT, pathlib.Path("debug.apk"), 4096)
checks = []


def note(name, **fields):
    checks.append({"check": name, **fields})
    print(name, fields, flush=True)


def density():
    value = adb("shell", "wm", "density").stdout.decode()
    match = re.findall(r"(?:Physical|Override) density: (\d+)", value)
    return int(match[-1]) / 160


def check_target(node, name):
    if node is None:
        raise RuntimeError("Missing accessibility action: " + name)
    x1, y1, x2, y2 = bounds(node)
    d = density()
    w, h = (x2 - x1) / d, (y2 - y1) / d
    # One physical pixel rounding tolerance, not a smaller dp target.
    if w + 1/d < 48 or h + 1/d < 48:
        raise RuntimeError(f"Small touch target: {name} {w:.1f}x{h:.1f}dp")
    note(name, widthDp=round(w, 1), heightDp=round(h, 1), label=label(node))


def launch():
    adb("shell", "am", "force-stop", PACKAGE)
    adb("shell", "am", "start", "-W", "-n", ACTIVITY)
    return ui.wait_for("Important Tasks", "Submit project proposal")


def named(root, name):
    return next((n for n in app_nodes(root) if n.get("clickable") == "true" and label(n) == name), None)


original = adb("shell", "settings", "get", "system", "font_scale").stdout.decode().strip()
try:
    ui.stage = "normal-font"
    root = launch()
    ui.shot("normal-font")
    check_target(named(root, "Settings"), "Settings")
    check_target(named(root, "Add task"), "Add task")
    task = checkbox_for(root, "Submit project proposal")
    check_target(task, "Task completion")
    if label(task) != "Mark complete: Submit project proposal" or task.get("checkable") != "true":
        raise RuntimeError("Task completion must have an accessible name and checked state")
    note("Unchecked state exposed", checked=task.get("checked"))
    ui.tap(task)
    ui.stage = "completed"
    root = ui.wait_for("Completed Tasks (1)")
    ui.tap(find_label(root, "Completed Tasks (1)", clickable=True))
    done = ui.wait_for("Mark incomplete: Submit project proposal")
    restored = named(done, "Mark incomplete: Submit project proposal")
    check_target(restored, "Restore completed task")
    if restored.get("checked") != "true":
        raise RuntimeError("Completed task checked state unavailable")
    note("Checked state exposed")
    ui.tap(restored)
    ui.wait_for("Nothing completed yet")
    adb("shell", "input", "keyevent", "KEYCODE_BACK")
    ui.wait_for("Completed Tasks (0)")

    adb("shell", "settings", "put", "system", "font_scale", "2.0")
    time.sleep(2)
    ui.stage = "font-200-percent"
    root = launch()
    ui.shot("font-200-percent-home")
    check_target(checkbox_for(root, "Submit project proposal"), "Large-text task completion")
    check_target(named(root, "Settings"), "Large-text settings")
    ui.tap(named(root, "Settings"))
    ui.stage = "font-200-percent-settings"
    ui.wait_for("Settings", "Accent colour")
    ui.shot("font-200-percent-settings")
    note("200 percent settings visible")
    adb("shell", "input", "keyevent", "KEYCODE_BACK")
    root = ui.wait_for("Important Tasks")
    ui.tap(named(root, "Add task"))
    ui.stage = "font-200-percent-add"
    ui.wait_for("Task title", "Tag (optional)")
    ui.shot("font-200-percent-task-editor")
    note("200 percent task editor visible")
    result = {"status": "passed", "checks": checks}
    (OUT / "accessibility-result.json").write_text(json.dumps(result, indent=2))
finally:
    if original == "null":
        adb("shell", "settings", "delete", "system", "font_scale", check=False)
    else:
        adb("shell", "settings", "put", "system", "font_scale", original, check=False)
    adb("shell", "am", "force-stop", PACKAGE, check=False)
