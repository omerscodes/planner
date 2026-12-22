#!/usr/bin/env python3
"""Capture untouched screenshots from the existing app on a disposable emulator."""
import pathlib
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

OUT = pathlib.Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
PACKAGE = "com.planner.app"
DUMP = "/sdcard/planner-preview.xml"

def adb(*args, check=True):
    return subprocess.run(["adb", *args], check=check, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE)

def start_home():
    adb("shell", "am", "force-stop", PACKAGE)
    adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity")
    return wait_for("Important Tasks", "Daily Tasks")

def hierarchy():
    adb("shell", "rm", "-f", DUMP)
    adb("shell", "uiautomator", "dump", DUMP)
    return ET.fromstring(adb("shell", "cat", DUMP).stdout)

def label(node):
    return " ".join(node.get(k, "") for k in ("text", "content-desc")).strip()

def wait_for(*labels):
    end = time.monotonic() + 40
    while time.monotonic() < end:
        try:
            root = hierarchy()
            text = " ".join(label(n) for n in root.iter("node"))
            if all(s in text for s in labels):
                return root
        except (subprocess.CalledProcessError, ET.ParseError):
            pass
        time.sleep(1)
    raise RuntimeError("Screen did not expose expected labels: " + ", ".join(labels))

def bounds(node):
    nums = [int(n) for n in re.findall(r"\d+", node.get("bounds", ""))]
    return tuple(nums) if len(nums) == 4 else (0, 0, 0, 0)

def tap(node):
    x1, y1, x2, y2 = bounds(node)
    if x1 >= x2 or y1 >= y2:
        raise RuntimeError("Cannot tap a node with empty bounds")
    adb("shell", "input", "tap", str((x1+x2)//2), str((y1+y2)//2))

def tap_text(root, text):
    node = next((n for n in root.iter("node") if text in label(n)
                 and n.get("clickable") == "true"), None)
    if node is None:
        node = next((n for n in root.iter("node") if text in label(n)), None)
    if node is None:
        raise RuntimeError("No UI element: " + text)
    tap(node)

def right_icon(root, top):
    # Existing app icons have empty semantics labels. Locate clickable,
    # compact right-hand rectangles rather than hard-coding a resolution.
    width = max(bounds(n)[2] for n in root.iter("node"))
    nodes = []
    for n in root.iter("node"):
        x1,y1,x2,y2 = bounds(n)
        if n.get("clickable")=="true" and not label(n) and x1>width*.65 and x2>x1 and y2>y1:
            nodes.append(n)
    if not nodes:
        raise RuntimeError("No matching right-hand control")
    return min(nodes, key=lambda n: bounds(n)[1]) if top else max(nodes,key=lambda n: bounds(n)[1])

def shot(name):
    time.sleep(.5)
    data = adb("exec-out", "screencap", "-p").stdout
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise RuntimeError("No PNG captured")
    (OUT / (name + ".png")).write_bytes(data)
    print("Captured", name, flush=True)

def completed_screen():
    root = start_home()
    task = next(n for n in root.iter("node") if "Submit project proposal" in label(n))
    x1,y1,x2,y2 = bounds(task)
    candidates = []
    for n in root.iter("node"):
        a,b,c,d = bounds(n)
        if n.get("clickable") == "true" and not label(n) and 0 < c <= x1 and b < d and y1 <= (b+d)/2 <= y2:
            candidates.append(n)
    if not candidates:
        raise RuntimeError("Could not locate sample task's checkbox")
    tap(max(candidates, key=lambda n: bounds(n)[2]))
    root = wait_for("Completed Tasks (1)")
    tap_text(root, "Completed Tasks")
    wait_for("Submit project proposal", "Clear non-recurring")

screens = [
    ("home", lambda: start_home()),
    ("settings", lambda: (tap(right_icon(start_home(), top=True)), wait_for("Settings", "Accent colour"))),
    ("add-task", lambda: (tap(right_icon(start_home(), top=False)), wait_for("New task", "Tag (optional)"))),
    ("completed", completed_screen),
]
for name, navigate in screens:
    try:
        navigate()
        shot(name)
    except Exception as e:
        print("Could not capture", name, ":", e, file=sys.stderr, flush=True)
        # Preserve evidence for other screens, rather than losing all images.
        (OUT / (name + "-error.txt")).write_text(str(e))
if not (OUT / "home.png").exists():
    raise SystemExit("No home screenshot captured")
