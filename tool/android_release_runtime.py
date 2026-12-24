#!/usr/bin/env python3
"""Test the bundle-derived non-debuggable APK on a clean emulator."""
import json
import pathlib
import sys
import android_preview as ui

apk = pathlib.Path(sys.argv[2]).resolve()
expected = int(sys.argv[3])
page = int(ui.adb("shell", "getconf", "PAGE_SIZE").stdout.strip())
if page != expected:
    raise RuntimeError(f"Wrong emulator page size: {page}; expected {expected}")
ui.adb("install", "-r", str(apk))
ui.adb("shell", "pm", "grant", ui.PACKAGE, "android.permission.POST_NOTIFICATIONS", check=False)
# Real UI interaction; no run-as/debug-only database shortcuts.
ui.completed_screen()
ui.start_home()
ui.wait_for("Completed Tasks (1)")
ui.shot("release-after-restart")
(ui.OUT / "result.json").write_text(json.dumps(
    {"pageSize": page, "apk": apk.name, "taskCompletionPersisted": True, "status": "passed"}, indent=2))
