#!/usr/bin/env python3
"""Capture untouched screenshots from the existing app on a disposable emulator."""
import json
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

def start_home(*, retain_examples=True):
    adb("shell", "am", "force-stop", PACKAGE)
    adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity")
    root = wait_for("Important Tasks")
    if not retain_examples:
        return root
    if any(label(n) == "Keep examples" for n in root.iter("node")):
        tap_text(root, "Keep examples")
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
    # Current builds expose named actions; keep geometric fallback for
    # the historical APK used by the in-place upgrade test.
    action = "Settings" if top else "Add task"
    named = next((n for n in root.iter("node") if label(n) == action
                  and n.get("clickable") == "true"
                  and bounds(n)[2] > bounds(n)[0] and bounds(n)[3] > bounds(n)[1]), None)
    if named is not None: return named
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
    from android_release_runtime import checkbox_for
    tap(checkbox_for(root, "Submit project proposal"))
    root = wait_for("Completed Tasks (1)")
    tap_text(root, "Completed Tasks")
    wait_for("Submit project proposal", "Clear non-recurring")

def verify_setup_help():
    root = start_home()
    tap(right_icon(root, top=True))
    root = wait_for("Settings", "Widget and lock-screen setup")
    for _ in range(12):
        if any("Widget and lock-screen setup" in label(n) for n in root.iter("node")):
            tap_text(root, "Widget and lock-screen setup")
            wait_for("Add home widget", "Notification settings", "Close")
            shot("widget-setup-help")
            (OUT/"widget-setup-help.txt").write_text("Setup guide visible in real Flutter UI. Launcher pin acceptance still requires user confirmation.\n")
            adb("shell", "input", "keyevent", "KEYCODE_BACK")
            return
        w=max(bounds(n)[2] for n in root.iter("node"))
        h=max(bounds(n)[3] for n in root.iter("node"))
        adb("shell", "input", "swipe", str(w//2), str(int(h*.81)),
            str(w//2), str(int(h*.24)), "450")
        time.sleep(.55)
        root=hierarchy()
    raise RuntimeError("Widget setup guide not found")

def enable_lock_card():
    # Only a disposable CI emulator is used; no personal data or permissions.
    adb("shell", "pm", "grant", PACKAGE, "android.permission.POST_NOTIFICATIONS")
    root = start_home()
    tap(right_icon(root, top=True))
    root = wait_for("Settings", "Widget and lock-screen setup")
    for _ in range(12):
        matches = [n for n in root.iter("node")
                   if "Lock Screen card" in label(n) and "Android notification settings" not in label(n)]
        if matches:
            print("Lock card setting:", [label(n) for n in matches], flush=True)
            chosen = next((n for n in matches if n.get("clickable") == "true"), matches[0])
            tap(chosen)
            break
        w=max(bounds(n)[2] for n in root.iter("node"))
        h=max(bounds(n)[3] for n in root.iter("node"))
        adb("shell", "input", "swipe", str(w//2), str(int(h*.81)),
            str(w//2), str(int(h*.24)), "450")
        time.sleep(.55)
        root=hierarchy()
    else:
        raise RuntimeError("Lock Screen card switch not found")
    end=time.monotonic()+25
    while time.monotonic()<end:
        prefs=adb("shell","run-as",PACKAGE,"cat","shared_prefs/planner_lock.xml",check=False).stdout.decode(errors="replace")
        dump=adb("shell","dumpsys","notification","--noredact").stdout.decode(errors="replace")
        if 'name="enabled" value="true"' in prefs and "planner_lock_card" in dump and "4201" in dump:
            (OUT/"lock-card-state.txt").write_text(prefs)
            return
        time.sleep(1)
    raise RuntimeError("Switch did not produce the lock-screen notification")

def systemui_root(*labels, timeout=35):
    end=time.monotonic()+timeout
    while time.monotonic()<end:
        try:
            root=hierarchy()
            nodes=[n for n in root.iter("node") if n.get("package")=="com.android.systemui"]
            strings=" ".join(label(n) for n in nodes)
            if nodes and all(s in strings for s in labels):
                return root
        except (subprocess.CalledProcessError, ET.ParseError):
            pass
        time.sleep(.5)
    raise RuntimeError("System UI did not expose: "+", ".join(labels))

def expand_card(root):
    ui=[n for n in root.iter("node") if n.get("package")=="com.android.systemui"]
    if any("Submit project proposal" in label(n) for n in ui):
        return root
    candidates=[n for n in ui if ("expand_button" in n.get("resource-id","")
                                or "expand notification" in label(n).lower()
                                or label(n).lower()=="expand") and bounds(n)[2]>bounds(n)[0]]
    # Choose the notification's expand affordance, not a generic quick-settings control.
    for n in candidates:
        if "notification" in label(n).lower() or "expand_button" in n.get("resource-id",""):
            tap(n)
            try:
                return systemui_root("Submit project proposal",timeout=6)
            except RuntimeError:
                pass
    # Fallback: drag down on the Planner notification's own summary.
    root=systemui_root("Planner")
    nodes=[n for n in root.iter("node") if n.get("package")=="com.android.systemui"
           and ("of 11 done" in label(n) or "Planner"==label(n))]
    if nodes:
        a,b,c,d=bounds(nodes[-1])
        h=max(bounds(n)[3] for n in root.iter("node"))
        x=(a+c)//2; y=(b+d)//2
        adb("shell","input","swipe",str(x),str(y),str(x),str(min(h-15,y+int(h*.25))),"500")
    return systemui_root("Submit project proposal",timeout=12)

def native_journal():
    raw = adb("shell", "run-as", PACKAGE, "cat",
              "shared_prefs/planner_native_journal.xml", check=False).stdout
    if not raw:
        return []
    node = ET.fromstring(raw).find("./string[@name='actions']")
    return json.loads(node.text) if node is not None and node.text else []

def snapshot_state():
    raw = adb("shell", "run-as", PACKAGE, "cat",
              "shared_prefs/HomeWidgetPreferences.xml").stdout
    node = ET.fromstring(raw).find("./string[@name='planner_state_json']")
    return json.loads(node.text)

def verify_reconciled(action, timeout=20):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        state = snapshot_state()
        task = next((t for t in state["tasks"] if t["id"] == action["taskId"]), None)
        if task and task["isDone"] == action["done"] and not any(
                a["id"] == action["id"] for a in native_journal()):
            return
        time.sleep(.4)
    raise RuntimeError("Native action was not reconciled into app snapshot")

def kill_background_process():
    # am kill models process reclamation, unlike force-stop which deliberately
    # disables background triggers and is not representative of normal use.
    adb("shell", "am", "kill", PACKAGE)
    end = time.monotonic() + 8
    while time.monotonic() < end:
        if not adb("shell", "pidof", PACKAGE, check=False).stdout.strip():
            return
        time.sleep(.3)
    raise RuntimeError("Could not verify that Planner's background process died")

def wait_action(before, kind, task_id=None, timeout=10):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        for a in native_journal():
            if a["id"] not in before and a["kind"] == kind and (
                    task_id is None or a.get("taskId") == task_id):
                return a
        time.sleep(.25)
    return None

def tap_action(root, resource, kind, task_id=None, required=True):
    node = next((n for n in root.iter("node")
                 if n.get("resource-id", "").endswith(":id/"+resource)
                 and bounds(n)[2] > bounds(n)[0]), None)
    if node is None:
        if required:
            raise RuntimeError("Visible action not found: " + resource)
        return None
    before = {a["id"] for a in native_journal()}
    tap(node)
    action = wait_action(before, kind, task_id)
    if required and action is None:
        raise RuntimeError("Real UI tap did not persist: " + resource)
    return action

def lock_preview(verify=False):
    if verify:
        adb("shell","wm","size","1080x1920")
        adb("shell","wm","density","420")
    enable_lock_card()
    adb("shell","input","keyevent","KEYCODE_HOME")
    adb("shell","cmd","statusbar","expand-notifications")
    root=systemui_root("Planner")
    (OUT/"shade-before.xml").write_bytes(ET.tostring(root))
    shot("notification-summary")
    try:
        root=expand_card(root)
        (OUT/"shade-expanded.xml").write_bytes(ET.tostring(root))
        shot("notification-expanded")
        if verify:
            # Real SystemUI notification, not an injected broadcast.
            a = tap_action(root, "lchk1", "done", "t_seed_1")
            if a.get("done") is not True:
                raise RuntimeError("First lock-card check did not complete task")
            root = expand_card(systemui_root("Planner"))
            a = tap_action(root, "lchk1", "done", "t_seed_1")
            if a.get("done") is not False:
                raise RuntimeError("Second lock-card check did not undo task")
            root = expand_card(systemui_root("Planner"))
            tap_action(root, "lnext", "page")
            (OUT/"shade-actions.txt").write_text("Real notification accessible check/page taps persisted.\n")
    except Exception as e:
        (OUT/"notification-expanded-error.txt").write_text(str(e))
        if verify:
            raise
    if verify:
        # Page back using the real paired home widget. This also tests that a
        # notification page change propagates to the other native surface.
        adb("shell","cmd","statusbar","collapse")
        adb("shell","input","keyevent","KEYCODE_HOME")
        root = hierarchy()
        tap_action(root,"btn_up","page")
        wait_for("Submit project proposal")
    adb("shell","cmd","statusbar","collapse")
    # Opt into lock-screen content in a disposable emulator and set a test PIN,
    # so the next screenshot is genuine secure-keyguard System UI.
    for key in ("lock_screen_show_notifications","lock_screen_allow_private_notifications",
                "lock_screen_show_silent_notifications"):
        adb("shell","settings","put","secure",key,"1")
    pin=adb("shell","locksettings","set-pin","2468",check=False)
    (OUT/"pin-setup.txt").write_bytes(pin.stdout+pin.stderr)
    adb("shell","input","keyevent","KEYCODE_SLEEP")
    time.sleep(3)
    adb("shell","input","keyevent","KEYCODE_WAKEUP")
    time.sleep(2)
    policy=adb("shell","dumpsys","window","policy").stdout
    trust=adb("shell","dumpsys","trust").stdout
    (OUT/"lockscreen-policy.txt").write_bytes(policy)
    (OUT/"lockscreen-trust.txt").write_bytes(trust)
    root=systemui_root(timeout=15)
    (OUT/"lockscreen.xml").write_bytes(ET.tostring(root))
    shot("lockscreen")
    if any("Planner" in label(n) for n in root.iter("node")):
        try:
            root=expand_card(root)
            (OUT/"lockscreen-expanded.xml").write_bytes(ET.tostring(root))
            shot("lockscreen-expanded")
            if verify:
                # Secure keyguard support is OS policy dependent. Report actual
                # evidence rather than bypassing authentication or pretending.
                before_lock = adb("shell","dumpsys","trust").stdout.decode()
                if "deviceLocked=1" not in before_lock:
                    raise RuntimeError("Secure keyguard was not active")
                a = tap_action(root, "lchk1", "done", "t_seed_1", required=False)
                after_lock = adb("shell","dumpsys","trust").stdout.decode()
                status = ("persisted-while-locked" if a and "deviceLocked=1" in after_lock
                          else "OS-blocked-or-unlock-required")
                (OUT/"secure-keyguard-action.txt").write_text(status+"\n")
                print("Secure keyguard task tap:", status, flush=True)
        except Exception as e:
            (OUT/"lockscreen-expanded-error.txt").write_text(str(e))
            if verify:
                (OUT/"secure-keyguard-action.txt").write_text("secure-keyguard-interaction-unverified\n")
    else:
        if verify:
            (OUT/"secure-keyguard-action.txt").write_text("secure-keyguard-card-not-accessible\n")
        (OUT/"lockscreen-note.txt").write_text("No Planner text found on System UI keyguard; preserve actual unedited screenshot for diagnosis.")

def launcher_widget_preview(verify=False):
    """Place the real Planner AppWidget using Android's launcher UI."""
    # Use a common portrait screen in this disposable emulator. The original
    # 320dp launcher may filter out the widget's 4x4 minimum placement.
    adb("shell","wm","size","1080x1920")
    adb("shell","wm","density","420")
    time.sleep(1)
    start_home()  # seed app state before the launcher binds the widget
    # Freshly installed APKs can be missing from the launcher's cached picker.
    # Restart only the disposable emulator's own launcher, preserving its data.
    launcher=adb("shell","cmd","package","resolve-activity","--brief","-a","android.intent.action.MAIN","-c","android.intent.category.HOME").stdout.decode().strip().splitlines()[-1].split("/")[0]
    (OUT/"provider-before.txt").write_bytes(adb("shell","dumpsys","appwidget").stdout)
    (OUT/"installed-receivers.txt").write_bytes(adb("shell","cmd","package","query-receivers","--brief","-a","android.appwidget.action.APPWIDGET_UPDATE").stdout)
    if launcher in ("com.google.android.apps.nexuslauncher","com.android.launcher3"):
        adb("shell","am","force-stop",launcher)
    adb("shell","input","keyevent","KEYCODE_HOME")
    time.sleep(3)
    root=hierarchy()
    (OUT/"launcher-before.xml").write_bytes(ET.tostring(root))
    w=max(bounds(n)[2] for n in root.iter("node"))
    h=max(bounds(n)[3] for n in root.iter("node"))

    def snapshot(name):
        root=hierarchy()
        (OUT/(name+".xml")).write_bytes(ET.tostring(root))
        return root

    def has(root, text):
        return any(text.lower() in label(n).lower() for n in root.iter("node"))

    # Prefer the contextual widget picker for the Planner app icon itself.
    app_icon=next((n for n in root.iter("node") if label(n) in ("Planner","Planner Predicted app: Planner","Predicted app: Planner")),None)
    direct_picker=False
    if app_icon is not None:
        a,b,c,d=bounds(app_icon)
        x,y=(a+c)//2,(b+d)//2
        adb("shell","input","swipe",str(x),str(y),str(x),str(y),"1000")
        time.sleep(.7)
        root=snapshot("app-shortcut-menu")
        widget_shortcut=next((n for n in root.iter("node") if label(n).strip().lower() in ("widgets","widget")),None)
        if widget_shortcut is not None:
            tap(widget_shortcut)
            time.sleep(1)
            root=snapshot("app-specific-widget-picker")
            direct_picker=True
        else:
            adb("shell","input","keyevent","KEYCODE_BACK")
            adb("shell","input","keyevent","KEYCODE_HOME")
            time.sleep(.7)
    if not direct_picker:
        # Open normal picker by long-pressing empty wallpaper.
        for x,y in [(w//2,int(h*.37)), (w//2,int(h*.5)), (w//4,int(h*.27))]:
            adb("shell","input","swipe",str(x),str(y),str(x),str(y),"1000")
            time.sleep(.7)
            root=snapshot("launcher-menu")
            if has(root,"Widgets"):
                break
            adb("shell","input","keyevent","KEYCODE_BACK")
            adb("shell","input","keyevent","KEYCODE_HOME")
        else:
            raise RuntimeError("Launcher widget menu not exposed")
        tap_text(root,"Widgets")
        time.sleep(.9)
        root=snapshot("widget-picker")

    def actual_planner(root):
        return any("planner" in label(n).lower() and "EditText" not in n.get("class","")
                   and "search" not in n.get("resource-id","").lower()
                   for n in root.iter("node"))

    # Search where supported. Otherwise scroll the alphabetically sorted list.
    search=next((n for n in root.iter("node") if "EditText" in n.get("class","")
                 and ("search" in label(n).lower() or "search" in n.get("resource-id","").lower())),None)
    if search is None:
        search=next((n for n in root.iter("node") if "Search widgets" in label(n)),None)
    if search is not None:
        tap(search)
        adb("shell","input","text","Planner")
        time.sleep(.9)
        root=snapshot("widget-search")
        if actual_planner(root):
            # Close the keyboard, not the picker, to provide room for widget previews.
            adb("shell","input","keyevent","KEYCODE_BACK")
            time.sleep(.6)
            root=snapshot("widget-search-results")
    if has(root,"No widgets or shortcuts found"):
        clear=next((n for n in root.iter("node") if "Clear text" in label(n)),None)
        if clear is not None:
            tap(clear)
            time.sleep(.5)
        adb("shell","input","keyevent","KEYCODE_BACK")
        time.sleep(.6)
        root=snapshot("widget-picker-after-clear")
        # If Back dismissed the search/picker, open it again without a query.
        if not has(root,"Widgets"):
            adb("shell","input","keyevent","KEYCODE_HOME")
            time.sleep(.5)
            adb("shell","input","swipe",str(w//2),str(int(h*.37)),
                str(w//2),str(int(h*.37)),"1000")
            time.sleep(.6)
            menu=hierarchy()
            tap_text(menu,"Widgets")
            time.sleep(.65)
            root=snapshot("widget-picker-reopened")
        # Before scrolling, touch a list entry (not the search box) if keyboard
        # still covers the list; subsequent swipes start within the list.
        if any("inputmethod" in n.get("package","") for n in root.iter("node")):
            adb("shell","input","keyevent","KEYCODE_BACK")
            time.sleep(.45)
            root=snapshot("widget-picker-keyboard-hidden")
    for _ in range(24):
        if actual_planner(root):
            break
        adb("shell","input","swipe",str(w//2),str(int(h*.80)),str(w//2),str(int(h*.26)),"450")
        time.sleep(.45)
        root=snapshot("widget-picker-scroll")
    else:
        raise RuntimeError("Planner widget not found in launcher picker")

    def placed(root):
        # Verify an actual active widget provider and a task label visible
        # on the launcher rather than relying on the widget-picker preview.
        dump=adb("shell","dumpsys","appwidget").stdout.decode(errors="replace")
        (OUT/"appwidget-state.txt").write_text(dump)
        visible=any("Submit project proposal" in label(n) or "Call the dentist" in label(n)
                    for n in root.iter("node"))
        launcher_visible=any("launcher" in n.get("package","").lower() and
            ("workspace" in n.get("resource-id","") or label(n)=="Home") for n in root.iter("node"))
        # Require the same actual widget record to contain both the Launcher
        # host and Planner provider, not merely a registered provider.
        active=bool(re.search(r"host=.*(?:launcher|nexuslauncher)[^\n]*\n\s*provider=.*com\.planner\.app",dump,re.I))
        return visible and launcher_visible and active

    def finish_widget():
        # Pixel Launcher initially exposes only resize handles, not child
        # RemoteViews. Leave resize mode before reading the accessibility tree.
        root = hierarchy()
        if any("widget_resize" in n.get("resource-id","") for n in root.iter("node")):
            adb("shell","input","keyevent","KEYCODE_BACK")
            time.sleep(.4)
            adb("shell","input","keyevent","KEYCODE_HOME")
        end = time.monotonic()+20
        while time.monotonic()<end:
            try:
                root = snapshot("launcher-ready")
                if placed(root):
                    shot("home-screen-widget")
                    if verify:
                        kill_background_process()
                        a = tap_action(root, "chk1", "done", "t_seed_1")
                        if a.get("done") is not True:
                            raise RuntimeError("Widget task not completed")
                        # Open the app only AFTER the widget action is durable.
                        adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity")
                        wait_for("Important Tasks", "Daily Tasks")
                        verify_reconciled(a)
                        (OUT/"process-death-recovery.txt").write_text(
                            "Background process absent; launcher tap persisted and was reconciled on app launch.\n")
                        adb("shell", "input", "keyevent", "KEYCODE_HOME")
                        root = wait_for("Submit project proposal")
                        a = tap_action(root, "chk1", "done", "t_seed_1")
                        if a.get("done") is not False:
                            raise RuntimeError("Widget task not restored")
                        root = wait_for("Submit project proposal")
                        tap_action(root,"btn_down","page")
                        root = hierarchy()
                        tap_action(root,"btn_up","page")
                        (OUT/"launcher-actions.txt").write_text("Real launcher accessible check and paging taps persisted.\n")
                    return True
            except (subprocess.CalledProcessError, ET.ParseError):
                pass
            time.sleep(.4)
        return False

    # Select Planner in the normal picker to expose its preview.
    if not direct_picker:
        candidate=next((n for n in root.iter("node") if "Planner" in label(n)
                        and "EditText" not in n.get("class","") and "app_title" in n.get("resource-id","")),None)
        if candidate is not None:
            tap(candidate)
            time.sleep(.7)
            root=snapshot("planner-widget-picker")
    if has(root,"Add"):
        # Current launchers sometimes provide an explicit Add button.
        nodes=[n for n in root.iter("node") if label(n).strip().lower() in ("add","add widget")
               and bounds(n)[2]>bounds(n)[0]]
        if nodes:
            tap(nodes[-1])
            time.sleep(1.2)
            root=snapshot("launcher-added")
            if finish_widget():
                return

    # If no Add button, tap the actual preview before attempting a drag.
    # Select a sizeable preview rectangle whose id/description denotes the widget.
    def previews(root):
        out=[]
        for n in root.iter("node"):
            a,b,c,d=bounds(n)
            res=n.get("resource-id","").lower()
            desc=label(n).lower()
            if c-a>=w*.35 and d-b>=h*.15 and ("preview" in res or "widget_cell" in res or
                ("planner" in desc and ("4" in desc or "widget" in desc))):
                out.append(n)
        return sorted(out,key=lambda n: (bounds(n)[2]-bounds(n)[0])*(bounds(n)[3]-bounds(n)[1]),reverse=True)

    choices=previews(root)
    if not choices:
        raise RuntimeError("No Planner widget preview with usable bounds")
    tap(choices[0])
    time.sleep(.6)
    root=snapshot("planner-widget-preview-selected")
    nodes=[n for n in root.iter("node") if label(n).strip().lower() in ("add","add widget")
           and bounds(n)[2]>bounds(n)[0]]
    if nodes:
        tap(nodes[-1])
        time.sleep(1.2)
        root=snapshot("launcher-added")
        if finish_widget():
            return

    # Older launchers require holding the widget preview then dragging.
    choices=previews(root) or choices
    a,b,c,d=bounds(choices[0])
    x,y=(a+c)//2,(b+d)//2
    adb("shell","input","motionevent","DOWN",str(x),str(y))
    time.sleep(.95)
    adb("shell","input","motionevent","MOVE",str(w//2),str(int(h*.37)))
    time.sleep(.35)
    adb("shell","input","motionevent","UP",str(w//2),str(int(h*.37)))
    time.sleep(1.5)
    root=snapshot("launcher-after-drag")
    if not placed(root):
        # Confirmations depend on the launcher, and are only tapped when visible.
        for n in root.iter("node"):
            if label(n).strip().lower() in ("create widget","add widget","add"):
                tap(n)
                time.sleep(1)
                root=snapshot("launcher-widget-confirmed")
                break
    if not finish_widget():
        shot("widget-placement-diagnostic")
        raise RuntimeError("Could not verify Planner widget on actual launcher")

def open_task_editor_preview():
    root = start_home()
    # The fixed 1080x1920 reference profile is set by app_previews. Some
    # Android accessibility exports initially include an empty duplicate
    # semantic FAB node; retry after the layout is settled.
    time.sleep(1)
    root = hierarchy()
    named = next((n for n in root.iter("node") if label(n) == "Add task"
                  and n.get("clickable") == "true"
                  and bounds(n)[2] > bounds(n)[0] and bounds(n)[3] > bounds(n)[1]), None)
    if named is not None:
        tap(named)
    else:
        # Reference phone screenshot confirms the visible FAB midpoint.
        size = adb("shell", "wm", "size").stdout.decode()
        if "Override size: 1080x1920" not in size:
            raise RuntimeError("Unexpected display geometry for task editor capture")
        adb("shell", "input", "tap", "959", "1616")
    try:
        wait_for("Set due date", "Set reminder", "Add task")
    except RuntimeError:
        # The keyboard may cover the longer, labeled editor at compact height.
        if "mInputShown=true" not in adb("shell", "dumpsys", "input_method").stdout.decode(errors="replace"):
            raise
        adb("shell", "input", "keyevent", "KEYCODE_BACK")
        wait_for("Set due date", "Set reminder", "Add task")


def verify_widget_added_status():
    root = start_home()
    tap_text(root, "Widget and lock-screen setup")
    end = time.monotonic() + 25
    while time.monotonic() < end:
        root = hierarchy()
        if any(re.search(r"Home-screen widget: [1-9]\d* widgets? added", label(n)) for n in root.iter("node")):
            shot("widget-added-status")
            (OUT/"widget-added-status.txt").write_text("Actual launcher placement observed by Planner's setup status.\n")
            adb("shell", "input", "keyevent", "KEYCODE_BACK")
            return
        time.sleep(.5)
    raise RuntimeError("Planner did not report an actual added widget")


def app_previews():
    # Reference portrait phone resolution for Play Store preview assets.
    # Keep original UI pixels; no rendering or AI replacement of the app.
    adb("shell", "wm", "size", "1080x1920")
    adb("shell", "wm", "density", "420")
    adb("shell", "settings", "put", "system", "font_scale", "1.0")
    time.sleep(2)
    root = start_home(retain_examples=False)
    if any("Welcome to Planner" in label(n) for n in root.iter("node")):
        shot("first-run-guide")
    screens = [
        ("home", lambda: start_home()),
        ("settings", lambda: (tap(right_icon(start_home(), top=True)), wait_for("Settings", "Widget and lock-screen setup"))),
        ("add-task", open_task_editor_preview),
        ("completed", completed_screen),
    ]
    for name, navigate in screens:
        try:
            navigate()
            shot(name)
        except Exception as e:
            print("Could not capture", name, ":", e, file=sys.stderr, flush=True)
            (OUT / (name + "-error.txt")).write_text(str(e))
    missing = [name for name, _ in screens if not (OUT / (name + ".png")).exists()]
    if missing:
        raise RuntimeError("Required in-app screenshots missing: " + ", ".join(missing))

if __name__ == "__main__":
    mode = sys.argv[2] if len(sys.argv) > 2 else "app"
    if mode in ("app", "all"):
        app_previews()
    if mode in ("widget", "all"):
        launcher_widget_preview()
    if mode in ("lock", "all"):
        lock_preview()
    if mode == "verify":
        app_previews()
        # The completed screen intentionally toggles a seeded fixture item.
        # Reset only this disposable emulator's test data and display metrics
        # before the existing launcher / secure keyguard verification.
        adb("shell", "pm", "clear", PACKAGE)
        adb("shell", "wm", "size", "reset")
        adb("shell", "wm", "density", "reset")
        time.sleep(2)
        verify_setup_help()
        launcher_widget_preview(verify=True)
        verify_widget_added_status()
        lock_preview(verify=True)
