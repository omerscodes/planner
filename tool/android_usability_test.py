#!/usr/bin/env python3
"""Exercise the actual first-run Flutter UI on an isolated API 34 emulator.
Only the disposable test installation is reset; all data created is synthetic.
"""
import json
import pathlib
import sys
import time
import traceback
import xml.etree.ElementTree as ET

from android_release_runtime import PACKAGE, ACTIVITY, ReleaseRuntime, adb, app_nodes, bounds, label

OUT = pathlib.Path(sys.argv[1]); OUT.mkdir(parents=True, exist_ok=True)
ui = ReleaseRuntime(OUT, pathlib.Path('debug.apk'), 4096)
checks = []
TASK = 'My first task'
EDITED = 'My edited task'


def note(check):
    checks.append(check)
    print('PASS:', check, flush=True)


def read_state():
    raw = adb('shell', 'run-as', PACKAGE, 'cat', 'shared_prefs/HomeWidgetPreferences.xml').stdout
    return json.loads(ET.fromstring(raw).find("./string[@name='planner_state_json']").text)


def state_when(predicate, timeout=25):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        try:
            state = read_state()
            if predicate(state): return state
        except (RuntimeError, ET.ParseError, AttributeError, ValueError):
            pass
        time.sleep(.3)
    raise RuntimeError('Expected committed app snapshot not observed')


def visible_node(root, text, exact=False):
    for node in app_nodes(root):
        name = label(node)
        a, b, c, d = bounds(node)
        if (node.get('clickable') == 'true' and c > a and d > b and
                (name == text if exact else text in name)):
            return node
    return None


def control(text, *, exact=False, scroll=False, up=False):
    for _ in range(12 if scroll else 6):
        try:
            root = ui.hierarchy()
            node = visible_node(root, text, exact)
            if node is not None: return node
        except (RuntimeError, ET.ParseError):
            time.sleep(.5); continue
        if scroll:
            w = max(bounds(n)[2] for n in root.iter('node'))
            h = max(bounds(n)[3] for n in root.iter('node'))
            upper, lower = int(h*.35), int(h*.77)
            a, b = (upper, lower) if up else (lower, upper)
            adb('shell', 'input', 'swipe', str(w//2), str(a), str(w//2), str(b), '400')
        time.sleep(.5)
    raise RuntimeError('No visible clickable control: ' + text)


def tap(text, **opts): ui.tap(control(text, **opts))


def dialog_label(text):
    """Scroll inside the actual dialog content, not over its fixed actions."""
    for _ in range(15):
        root = ui.hierarchy()
        matches = [n for n in app_nodes(root) if text in label(n) and
                   bounds(n)[2] > bounds(n)[0] and bounds(n)[3] > bounds(n)[1]]
        if matches:
            return next((n for n in matches if n.get('clickable') == 'true'), matches[0])
        areas = [bounds(n) for n in app_nodes(root) if n.get('scrollable') == 'true']
        if not areas:
            raise RuntimeError('Guide provides no scrollable content')
        a, b, c, d = max(areas, key=lambda v: (v[2]-v[0]) * (v[3]-v[1]))
        adb('shell', 'input', 'swipe', str((a+c)//2), str(b+int((d-b)*.82)),
            str((a+c)//2), str(b+int((d-b)*.18)), '450')
        time.sleep(.4)
    raise RuntimeError('Guide does not expose: ' + text)


def field(value, replace=False):
    def first_field():
        nodes = sorted((n for n in app_nodes(ui.hierarchy()) if n.get('class') == 'android.widget.EditText'), key=lambda n: bounds(n)[1])
        if not nodes: raise RuntimeError('No visible edit field')
        return nodes[0]

    ui.tap(first_field())
    for _ in range(10):
        node = first_field()
        if node.get('focused') == 'true':
            break
        time.sleep(.3)
    else:
        raise RuntimeError('Text field did not receive input focus')
    # Wait for focus/IME layout, then clear more than the existing length.
    # Re-check the Android text before saving, rather than treating missed
    # adb key events as an application data-persistence failure.
    time.sleep(.5)
    if replace:
        for _ in range(3):
            old = first_field().get('text', '')
            if not old:
                break
            adb('shell', 'input', 'keyevent', 'KEYCODE_MOVE_END')
            adb('shell', 'input', 'keyevent', *(['KEYCODE_DEL'] * (len(old) + 4)))
            time.sleep(.3)
        assert not first_field().get('text', ''), 'Input driver did not clear the existing title'
    adb('shell', 'input', 'text', value.replace(' ', '%s'))
    for _ in range(10):
        actual = first_field().get('text', '')
        if actual == value:
            return
        time.sleep(.3)
    raise RuntimeError(f'Input driver entered {actual!r}, expected {value!r}')


def hide_keyboard():
    data = adb('shell', 'dumpsys', 'input_method').stdout.decode(errors='replace')
    if any(flag in data for flag in ('mInputShown=true', 'mIsInputViewShown=true', 'mImeWindowVis=0x3')):
        adb('shell', 'input', 'keyevent', 'KEYCODE_BACK')
        time.sleep(.6)


def choose_notification_permission(allow, timeout=20):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        try:
            root = ui.hierarchy()
            for node in root.iter('node'):
                rid = node.get('resource-id', '')
                name = label(node).lower().replace('’', "'")
                if node.get('package') == PACKAGE:
                    continue
                matches = ('permission_allow_button' in rid or name == 'allow') if allow else (
                    "don't allow" in name or 'permission_deny' in rid)
                if matches:
                    ui.tap(node)
                    return True
        except (RuntimeError, ET.ParseError): pass
        time.sleep(.4)
    return False


def launch():
    adb('shell', 'am', 'start', '-W', '-n', ACTIVITY)
    return ui.wait_for('Completed Tasks')


try:
    ui.stage = 'fresh-first-launch'
    adb('shell', 'pm', 'clear', PACKAGE)
    adb('shell', 'pm', 'revoke', PACKAGE, 'android.permission.POST_NOTIFICATIONS', check=False)
    adb('shell', 'pm', 'clear-permission-flags', PACKAGE, 'android.permission.POST_NOTIFICATIONS', 'user-set', 'user-fixed', check=False)
    launch()
    ui.wait_for('Welcome to Planner', 'Remove examples', 'Keep examples')
    ui.shot('first-launch-guide')
    tap('Remove examples', exact=True)
    state_when(lambda s: len(s['tasks']) == 0 and len(s['categories']) == 3)
    ui.wait_for('Completed Tasks (0)')
    note('First-run guide removed only starter examples; built-in lists remain; no notification prompt on launch')

    ui.stage = 'create-list'
    tap('Add list', exact=True, scroll=True)
    ui.wait_for('New list', 'Save')
    tap('Save', exact=True)
    # Flutter's TextField error/hint is not exported in UIAutomator XML.
    # The Flutter regression asserts 'Enter a name'; here verify the real
    # modal remains open without a committed blank list and capture the error.
    ui.wait_for('New list', 'Save', 'Cancel')
    assert len(read_state()['categories']) == 3
    ui.shot('blank-list-validation')
    field('Work')
    tap('Save', exact=True)
    state_when(lambda s: any(c['title'] == 'Work' for c in s['categories']))
    note('Empty list name rejected; valid custom list created from home')

    ui.stage = 'create-task-with-reminder'
    tap('Add task to Work', scroll=True)
    ui.wait_for('New task')
    field(TASK)
    hide_keyboard()
    tap('Set reminder', scroll=True)
    ui.wait_for('Select reminder date')
    tap('OK', exact=True)
    ui.wait_for('Select reminder time')
    tap('OK', exact=True)
    time.sleep(1)
    # The title must not regain input focus when the picker closes.
    root = ui.hierarchy()
    assert not any(n.get('class') == 'android.widget.EditText' and n.get('focused') == 'true' for n in app_nodes(root)), 'Reminder picker restored field focus'
    # The warning and submit button can be below the fold.
    control('Add task', exact=True, scroll=True)
    ui.wait_for('Notifications are blocked')
    ui.shot('reminder-blocked-message')
    # Permission is an explicit action. Decline the real system prompt; saving
    # must then return to the app with no second/unrequested permission prompt.
    tap('Allow notifications', exact=True, scroll=True)
    assert choose_notification_permission(False), 'Explicit notification request did not show Android prompt'
    tap('Add task', exact=True, scroll=True)
    ui.wait_for('Completed Tasks (0)')
    def own_task(s, title): return next((t for t in s['tasks'] if t['title'] == title), None)
    saved = state_when(lambda s: own_task(s, TASK) is not None and own_task(s, TASK)['hasReminder'])
    original_id = own_task(saved, TASK)['id']
    note('Explicit permission denied; task and reminder saved without a repeat permission prompt')

    ui.stage = 'edit-task'
    tap('Edit task: ' + TASK, scroll=True)
    ui.wait_for('Edit task')
    field(EDITED, replace=True)
    hide_keyboard()
    tap('Save', exact=True, scroll=True)
    state = state_when(lambda s: own_task(s, EDITED) is not None and len(s['tasks']) == 1)
    original = own_task(state, EDITED)
    assert original['id'] == original_id and original['hasReminder'] and any(c['id'] == original['categoryId'] and c['title'] == 'Work' for c in state['categories'])
    note('Editing task preserves one identity, selected list and reminder')

    ui.stage = 'complete-and-restore'
    tap('Mark complete: ' + EDITED, exact=True, scroll=True)
    state_when(lambda s: own_task(s, EDITED)['isDone'])
    tap('Completed Tasks (1)', exact=True)
    ui.wait_for('Tap a checked circle to restore a task.')
    tap('Mark incomplete: ' + EDITED, exact=True)
    state_when(lambda s: not own_task(s, EDITED)['isDone'])
    ui.wait_for('Nothing completed yet')
    adb('shell', 'input', 'keyevent', 'KEYCODE_BACK')
    note('Completed task is restored via its checked circle')

    ui.stage = 'setup-and-privacy'
    tap('Widget and lock-screen setup', exact=True)
    ui.wait_for('Home-screen widget: Not added yet', 'Lock Screen card')
    tap('Lock Screen card')
    # Toggling the card is independent from the explicit permission action.
    ui.wait_for('On in Planner, but Android notifications are blocked.')
    ui.shot('lock-card-blocked-status')
    tap('Hide task titles outside Planner', scroll=True)
    private_state = state_when(lambda s: s.get('hideTaskTitles') is True and s.get('lockScreenEnabled') is True)
    # The published snapshot must redact titles, so use stable IDs below.
    def private_task(s): return next((t for t in s['tasks'] if t['id'] == original_id), None)
    assert private_task(private_state) is not None and private_task(private_state)['title'] != EDITED
    note('Lock-card preference and privacy enabled; blocked Android state accurately reported')
    # Grant via the actual Android prompt after the earlier denial, not adb.
    tap('Allow notifications', exact=True, scroll=True, up=True)
    assert choose_notification_permission(True), 'Explicit second request did not show Android prompt'
    control('Lock Screen card', scroll=True, up=True)
    ui.wait_for('Card posted. Lock-screen visibility depends on Android settings.')
    assert private_task(read_state())['title'] != EDITED
    ui.shot('lock-card-posted-status')
    tap('Widget and lock-screen setup', scroll=True, up=True)
    ui.wait_for('Add home widget', 'Notification settings', 'Close')
    ui.shot('widget-manual-instructions')
    ui.tap(dialog_label('Phone-specific help'))
    dialog_label('Samsung Galaxy:')
    ui.shot('manufacturer-help')
    dialog_label('Xiaomi / Redmi / POCO:')
    tap('Close', exact=True)
    adb('shell', 'input', 'keyevent', 'KEYCODE_BACK')
    note('Explicit Android grant updates posted-card status immediately; privacy remains enabled and manual widget/OEM help reachable')

    ui.stage = 'confirm-bulk-clear'
    tap('Mark complete: ' + EDITED, exact=True, scroll=True)
    state_when(lambda s: private_task(s) is not None and private_task(s)['isDone'])
    tap('Completed Tasks (1)', exact=True)
    tap('Clear non-recurring', exact=True)
    ui.wait_for('Clear completed tasks?')
    tap('Cancel', exact=True)
    assert private_task(read_state())['isDone']
    tap('Clear non-recurring', exact=True)
    tap('Clear tasks', exact=True)
    state_when(lambda s: len(s['tasks']) == 0)
    note('Clear completed requires confirmation; cancellation preserves data')
    (OUT/'usability-result.json').write_text(json.dumps({'status': 'passed', 'checks': checks}, indent=2))
except Exception:
    (OUT/'usability-result.json').write_text(json.dumps({'status': 'failed', 'stage': ui.stage, 'checks': checks, 'error': traceback.format_exc()}, indent=2))
    ui.shot('failure')
    raise
finally:
    adb('shell', 'am', 'force-stop', PACKAGE, check=False)
