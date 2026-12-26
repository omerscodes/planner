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
    return wait_for_home_controls()


def named(root, name):
    return next((n for n in app_nodes(root) if n.get("clickable") == "true" and label(n) == name), None)


def wait_for_home_controls():
    # The home labels can exist while Flutter's FAB is still in its entrance
    # animation, and UIAutomator can briefly return a zero-sized semantics
    # node. Wait for a fresh visible target; never accept a sub-48dp one later.
    root = ui.wait_for("Important Tasks")
    keep = named(root, "Keep examples")
    if keep is not None:
        ui.tap(keep)
    root = ui.wait_for("Important Tasks", "Submit project proposal")
    deadline = time.monotonic() + 15
    while True:
        controls = [named(root, "Settings"), named(root, "Add task")]
        if all(node is not None and bounds(node)[0] < bounds(node)[2]
               and bounds(node)[1] < bounds(node)[3] for node in controls):
            return root
        if time.monotonic() >= deadline:
            raise RuntimeError("Home action controls never acquired visible bounds")
        time.sleep(.25)
        root = ui.wait_for("Important Tasks", "Submit project proposal", timeout=15)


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
    ui.wait_for("Settings", "Widget and lock-screen setup")
    ui.shot("font-200-percent-settings")
    note("200 percent settings visible")
    adb("shell", "input", "keyevent", "KEYCODE_BACK")
    root = wait_for_home_controls()
    check_target(named(root, "Add task"), "Large-text add task")
    ui.tap(named(root, "Add task"))
    ui.stage = "font-200-percent-add"
    # UIAutomator's XML format does not export AccessibilityNodeInfo.hintText.
    # Flutter tests independently check accessible names on these text fields.
    ui.wait_for("New task")
    # With the 200% text setting, the keyboard plus the explicit editor title
    # can cover lower controls. Close only the visible keyboard, not the sheet.
    ime = adb("shell", "dumpsys", "input_method").stdout.decode(errors="replace")
    if any(flag in ime for flag in ("mInputShown=true", "mIsInputViewShown=true", "mImeWindowVis=0x3")):
        adb("shell", "input", "keyevent", "KEYCODE_BACK")
    editor = ui.wait_for("New task", "Set due date", "Set reminder")
    fields = sorted(
        (n for n in app_nodes(editor) if n.get("class") == "android.widget.EditText"),
        key=lambda n: bounds(n)[1],
    )
    if len(fields) != 2 or any(
        n.get("focusable") != "true" or n.get("enabled") != "true" for n in fields
    ):
        raise RuntimeError("Expected two visible, enabled and focusable editor fields")
    for i, field in enumerate(fields, 1):
        check_target(field, f"Large-text editor field {i}")
    ui.shot("font-200-percent-task-editor")
    # At 200%, the full editor need not fit in one viewport. Scroll the
    # actual sheet until the submit action is fully visible and measurable.
    for _ in range(6):
        submit = named(editor, "Add task")
        d = density()
        if submit is not None:
            x1, y1, x2, y2 = bounds(submit)
            if (y2-y1)/d + 1/d >= 48 and (x2-x1)/d + 1/d >= 48:
                break
        w = max(bounds(n)[2] for n in editor.iter("node"))
        h = max(bounds(n)[3] for n in editor.iter("node"))
        adb("shell", "input", "swipe", str(w//2), str(int(h*.79)), str(w//2), str(int(h*.38)), "420")
        time.sleep(.5)
        editor = ui.hierarchy()
    check_target(named(editor, "Add task"), "Large-text submit")
    ui.shot("font-200-percent-task-editor-submit")
    note("200 percent task editor visible; input semantics verified by Flutter tests")
    result = {"status": "passed", "checks": checks}
    (OUT / "accessibility-result.json").write_text(json.dumps(result, indent=2))
finally:
    if original == "null":
        adb("shell", "settings", "delete", "system", "font_scale", check=False)
    else:
        adb("shell", "settings", "put", "system", "font_scale", original, check=False)
    adb("shell", "am", "force-stop", PACKAGE, check=False)
