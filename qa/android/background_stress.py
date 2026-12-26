#!/usr/bin/env python3
"""Disposable emulator-only QA: real reboot, idle, background alarms and SQLite.
Never run this on an emulator/device containing user data.
"""
import argparse
import hashlib
import json
import pathlib
import re
import sqlite3
import time
import traceback
import xml.etree.ElementTree as ET

from android_release_runtime import (
    PACKAGE, ACTIVITY, ReleaseRuntime, adb, app_nodes, bounds, label, find_label,
    read_page_size, notification_permission_required,
)

TEST_RUNNER = PACKAGE + ".test/androidx.test.runner.AndroidJUnitRunner"
NATIVE = PACKAGE + ".PlannerBackgroundStressTest"
QA_RECEIVER = PACKAGE + "/.StressQaReceiver"


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def wait_until(predicate, description, seconds=90):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if predicate():
            return
        time.sleep(1)
    raise RuntimeError("Timed out: " + description)


class Stress:
    def __init__(self, out, target, test, api, page):
        self.out, self.target, self.test = out, target, test
        self.result = {"status": "failed", "api": api, "pageSize": page, "checks": []}
        self.ui = ReleaseRuntime(out / "ui", target, page, api)
        self.stage = "setup"
        self.emulator_verified = False

    def file(self, name, *args, check=True, timeout=45):
        return self.ui.command_file("../" + name, *args, check=check, timeout=timeout)

    def note(self, name, **fields):
        self.result["checks"].append({"check": name, **fields})
        print("STRESS", name, fields, flush=True)

    def prefs(self, name):
        path = "shared_prefs/" + name + ".xml"
        # exec-out may report a zero host exit code for a remote cat failure.
        # A missing file is a valid empty preference store; unreadable existing
        # XML is not. Retry transient atomic-write races, never treat corruption
        # as an empty acknowledged journal.
        for attempt in range(6):
            r = adb("shell", "run-as", PACKAGE, "cat", path, check=False)
            raw = r.stdout + r.stderr if r.returncode else r.stdout
            if b"No such file or directory" in raw:
                return {}
            try:
                if r.returncode:
                    raise RuntimeError(raw.decode(errors="replace"))
                root = ET.fromstring(raw)
                require(root.tag == "map", "Invalid preference root")
                return {n.get("name"): n.text if n.tag == "string" else n.get("value") for n in root}
            except (ET.ParseError, RuntimeError):
                if attempt == 5:
                    raise RuntimeError("Unreadable preferences " + name + ": " + repr(raw[:150]))
                time.sleep(.3)

    def shared(self):
        return json.loads(self.prefs("HomeWidgetPreferences").get("planner_state_json", "{}"))

    def journal(self):
        return json.loads(self.prefs("planner_native_journal").get("actions", "[]"))

    def reminder(self, ident):
        raw = self.prefs("planner_reminders").get(ident)
        return json.loads(raw) if raw else None

    def notif(self, ident, tag="null"):
        r = adb("shell", "cmd", "notification", "list", check=False)
        for line in r.stdout.decode(errors="replace").splitlines():
            parts = line.strip().split("|")
            if len(parts) >= 5 and parts[1:4] == [PACKAGE, str(ident), tag]:
                return True
        # Older images may lack the list command; only match active records.
        raw = adb("shell", "dumpsys", "notification", "--noredact").stdout.decode(errors="replace")
        section = raw.split("Notification List:", 1)
        if len(section) == 2:
            for line in section[1].splitlines():
                if re.search(r"NotificationRecord\(", line) and f"pkg={PACKAGE} " in line:
                    if re.search(rf"\bid={ident}\b", line) and re.search(rf"\btag={re.escape(tag)}(?:\s|\)|$)", line):
                        return True
                elif re.match(r"^  [A-Za-z].*:$", line) and "NotificationRecord" not in line:
                    break
        return False

    def instrument(self, name, cls, count):
        r = self.file(name + ".txt", "shell", "am", "instrument", "-w", "-r", "-e", "class", cls,
                      TEST_RUNNER, timeout=360)
        log = (r.stdout + r.stderr).decode(errors="replace")
        print(log[-6000:], flush=True)
        require(re.search(rf"^OK \({count} tests?\)\s*$", log, re.M) and "FAILURES!!!" not in log,
                "Instrumentation suite did not pass: " + cls)

    def trigger(self, stage):
        log = self.file("trigger-" + stage + "-" + str(len(self.result["checks"])) + ".txt",
                        "shell", "am", "broadcast", "--receiver-foreground",
                        "-n", QA_RECEIVER, "-a", PACKAGE + ".qa.STRESS", "--es", "stage", stage)
        require(b"result=1" in log.stdout, "QA receiver did not complete: " + stage)

    def queue_actions(self):
        prior = {t["id"]: t["isDone"] for t in self.shared()["tasks"]}
        self.trigger("queue")
        wait_until(lambda: len(self.journal()) >= 20, "20 real PendingIntent deliveries", 45)
        actions = self.journal()
        require(len(actions) == 20 and len({a["id"] for a in actions}) == 20,
                "Lost or duplicate external actions")
        for ident, count in (("t_seed_1", 11), ("t_seed_2", 9)):
            changes = [a["done"] for a in actions if a.get("taskId") == ident]
            require(len(changes) == count and changes[-1] == (not prior[ident]),
                    "Wrong external action count or final state: " + ident)
        self.background()

    def foreground(self, expected):
        root = self.ui.launch("foreground")
        self.ui.wait_for(f"Completed Tasks ({2 if expected else 0})")
        def synced():
            shared = self.shared()
            ids = {t["id"]: t["isDone"] for t in shared.get("tasks", [])}
            return (len(ids) == 11 and ids.get("t_seed_1") == expected
                    and ids.get("t_seed_2") == expected and not self.journal())
        wait_until(synced, "Flutter committed expected state and acknowledged the native journal")
        self.ui.shot(f"foreground-{len(self.result['checks'])}")

    def enable_card(self):
        root = self.ui.launch("enable-card-home")
        control = find_label(root, "Settings", clickable=True)
        require(control is not None, "Named Settings button could not be found")
        self.ui.tap(control)
        root = self.ui.wait_for("Settings", "Widget and lock-screen setup")
        for _ in range(12):
            matches = [n for n in app_nodes(root) if "Lock Screen card" in label(n)]
            if matches:
                self.ui.tap(next((n for n in matches if n.get("clickable") == "true"), matches[0]))
                break
            w = max(bounds(n)[2] for n in app_nodes(root))
            h = max(bounds(n)[3] for n in app_nodes(root))
            adb("shell", "input", "swipe", str(w // 2), str(int(h*.81)),
                str(w // 2), str(int(h*.24)), "450")
            time.sleep(.6)
            root = self.ui.hierarchy()
        else:
            raise RuntimeError("Lock Screen card setting was not found")
        wait_until(lambda: self.shared().get("lockScreenEnabled") is True and self.notif(4201),
                   "Actual app setting committed and notification posted")
        self.ui.shot("card-enabled")
        adb("shell", "input", "keyevent", "KEYCODE_BACK")
        self.ui.wait_for("Important Tasks", "Daily Tasks")

    def background(self):
        adb("shell", "input", "keyevent", "KEYCODE_HOME")
        time.sleep(1)
        adb("shell", "am", "kill", PACKAGE)
        # A cached (but recently active) process can survive am kill on newer
        # Android. Kill the debug app's own PID without a force-stop, which
        # would cancel alarms and disable delivery.
        for _ in range(3):
            pids = adb("shell", "pidof", PACKAGE, check=False).stdout.decode().strip().split()
            if not pids:
                break
            for pid in pids:
                require(pid.isdigit(), "Unexpected application PID")
                adb("shell", "run-as", PACKAGE, "kill", "-9", pid, check=False)
            time.sleep(.5)
        wait_until(lambda: not adb("shell", "pidof", PACKAGE, check=False).stdout.strip(),
                   "background application process killed", 25)

    def verify_db(self, expected, name):
        # Force-stop only after reconciliation, never while testing ongoing
        # alarms. Copy the stopped debug app's actual SQLite DB and WAL.
        adb("shell", "am", "force-stop", PACKAGE)
        require(not adb("shell", "pidof", PACKAGE, check=False).stdout.strip(), "App still running")
        folder = self.out / name
        folder.mkdir()
        files = adb("shell", "run-as", PACKAGE, "ls", "-1", "databases").stdout.decode().splitlines()
        for suffix in ("", "-wal"):
            name_on_device = "planner.db" + suffix
            if name_on_device not in files:
                continue
            r = adb("exec-out", "run-as", PACKAGE, "cat", "databases/" + name_on_device)
            if not suffix:
                require(r.stdout.startswith(b"SQLite format 3\x00"), "Invalid database file")
            else:
                require(r.stdout[:4] in (bytes.fromhex("377f0682"), bytes.fromhex("377f0683")) or not r.stdout,
                        "Invalid SQLite WAL file")
            (folder / name_on_device).write_bytes(r.stdout)
        db = folder / "planner.db"
        require(db.is_file(), "SQLite database missing")
        with sqlite3.connect(db) as con:
            require(con.execute("PRAGMA quick_check").fetchall() == [("ok",)], "SQLite integrity failed")
            rows = con.execute("SELECT id, isDone FROM tasks ORDER BY id").fetchall()
        require(len(rows) == 11 and len({i for i, _ in rows}) == 11, "Task count/identity changed")
        done = {i for i, b in rows if b}
        require(done == ({"t_seed_1", "t_seed_2"} if expected else set()), f"Wrong SQLite task states: {done}")
        self.note("actual SQLite integrity and state", cycle=name, done=sorted(done), tasks=len(rows))

    def reboot(self):
        old_boot = adb("shell", "cat", "/proc/sys/kernel/random/boot_id").stdout.strip()
        require(any(t["id"] == "t_seed_7" and t.get("hasReminder") is True
                    for t in self.shared()["tasks"]), "Boot fixture is not a scheduled task")
        old_record = self.reminder("t_seed_7")
        require(old_record and old_record.get("armed"), "Future reminder not armed")
        self.file("pre-reboot-alarm.txt", "shell", "dumpsys", "alarm")
        adb("reboot")
        adb("wait-for-device", timeout=180)
        wait_until(lambda: adb("shell", "getprop", "sys.boot_completed", check=False).stdout.strip() == b"1"
                   and adb("shell", "cat", "/proc/sys/kernel/random/boot_id", check=False).stdout.strip() not in (b"", old_boot),
                   "Android reboot completion", 180)
        adb("shell", "input", "keyevent", "KEYCODE_WAKEUP", check=False)
        adb("shell", "wm", "dismiss-keyguard", check=False)
        adb("shell", "input", "keyevent", "82", check=False)
        new_boot = adb("shell", "cat", "/proc/sys/kernel/random/boot_id").stdout.strip()
        require(old_boot and new_boot and old_boot != new_boot, "Kernel did not reboot")
        def recovered():
            try:
                record = self.reminder("t_seed_7")
                return (record and record.get("armed") and record.get("token") != old_record["token"]
                        and record.get("at") == old_record["at"] and self.notif(4201))
            except (ET.ParseError, json.JSONDecodeError):
                return False
        wait_until(recovered, "boot receiver restores reminder and lock notification without Flutter launch", 90)
        require(len(self.journal()) == 20, "Pending actions lost during reboot")
        self.file("post-reboot-alarm.txt", "shell", "dumpsys", "alarm")
        alarm_text = (self.out / "post-reboot-alarm.txt").read_text(errors="replace")
        require("com.planner.app.action.REMINDER" in alarm_text, "No restored OS alarm found")
        self.note("real kernel reboot: local journal, notification, future alarm restored", actions=20)

    def idle(self):
        # Both system state and actual delivered notification must be verified.
        adb("shell", "dumpsys", "battery", "unplug")
        # BatteryService and PowerManager propagate the unplug event
        # asynchronously after a reboot. Reissue the request until the actual
        # state changes; never treat the shell command's exit code as proof.
        def battery_saver_active():
            adb("shell", "cmd", "power", "set-mode", "1")
            return adb("shell", "settings", "get", "global", "low_power").stdout.strip() == b"1"
        wait_until(battery_saver_active, "battery saver active", 30)
        adb("shell", "input", "keyevent", "KEYCODE_SLEEP")
        self.file("force-idle.txt", "shell", "cmd", "deviceidle", "force-idle")
        wait_until(lambda: adb("shell", "cmd", "deviceidle", "get", "deep").stdout.strip() == b"IDLE",
                   "device deep Doze", 25)
        self.file("doze-state.txt", "shell", "dumpsys", "deviceidle")
        require(any(t["id"] == "t_seed_8" and t.get("hasReminder") is True
                    for t in self.shared()["tasks"]), "Doze fixture is not a scheduled task")
        due = self.reminder("t_seed_8")
        require(due and due.get("armed"), "Idle reminder not armed")
        # The scheduler uses inexact alarms: Doze may defer delivery. It must
        # either post once or retain the outstanding record until exit.
        time.sleep(max(0, (due["at"] - time.time() * 1000) / 1000) + 15)
        delivered_in_idle = self.notif(4202, "t_seed_8")
        require(delivered_in_idle or self.reminder("t_seed_8") is not None,
                "Reminder vanished during Doze without a notification")
        self.restore_power()
        wait_until(lambda: self.notif(4202, "t_seed_8") and self.reminder("t_seed_8") is None,
                   "real one-shot alarm delivered after Doze exit", 180)
        require(self.notif(4201), "Lock card missing after Doze")
        self.file("post-idle-notifications.txt", "shell", "dumpsys", "notification", "--noredact")
        self.note("real deep Doze and battery saver; actual reminder delivered and consumed",
                  deliveredDuringIdle=delivered_in_idle)

    def restore_power(self):
        for args in (("shell", "cmd", "deviceidle", "unforce"),
                     ("shell", "cmd", "power", "set-mode", "0"),
                     ("shell", "dumpsys", "battery", "reset"),
                     ("shell", "input", "keyevent", "KEYCODE_WAKEUP"),
                     ("shell", "wm", "dismiss-keyguard")):
            adb(*args, check=False)

    def run(self):
        actual_api = int(adb("shell", "getprop", "ro.build.version.sdk").stdout.strip())
        require(actual_api == self.result["api"] and read_page_size() == self.result["pageSize"],
                "Incorrect emulator image or page size")
        require(any(adb("shell", "getprop", prop).stdout.strip() == b"1"
                    for prop in ("ro.kernel.qemu", "ro.boot.qemu")),
                "Refusing to run destructive tests outside an emulator")
        self.emulator_verified = True
        # sys.boot_completed can precede final BOOT_COMPLETED broadcast
        # dispatch by tens of seconds; isolate the concurrent reminder test
        # from initial boot restoration (tested explicitly in the next stage).
        time.sleep(35)
        adb("shell", "settings", "put", "global", "auto_time", "0")
        adb("shell", "settings", "put", "global", "auto_time_zone", "0")
        time.sleep(5)
        self.file("initial-boot-log.txt", "logcat", "-d", "-s", "ActivityManager:I")
        for p in (self.target, self.test):
            self.result[p.name + "Sha256"] = hashlib.sha256(p.read_bytes()).hexdigest()
            adb("install", "-r", str(p), timeout=120)
        adb("shell", "settings", "put", "system", "screen_off_timeout", "600000")
        if notification_permission_required(actual_api):
            adb("shell", "pm", "grant", PACKAGE, "android.permission.POST_NOTIFICATIONS")
        self.stage = "native stress"
        native_error = None
        try:
            self.instrument("native-stress", NATIVE, 4)
            self.note("native stress suite", concurrentToggles=494, taskCapacity=1000,
                      reminderRecords=48, corruptionRecovery=True, tests=4)
        except Exception as exc:
            native_error = str(exc)
            self.result["nativeError"] = native_error
            print("Native suite failed; still running independent lifecycle suite:", native_error, flush=True)
        self.file("pre-reboot-native-logcat.txt", "logcat", "-d", "-v", "threadtime", check=False)
        # Reset QA fixture only. Actual Flutter app must seed its own SQLite.
        adb("shell", "pm", "clear", PACKAGE)
        if notification_permission_required(actual_api):
            adb("shell", "pm", "grant", PACKAGE, "android.permission.POST_NOTIFICATIONS")
        self.stage = "Flutter initialization"
        self.enable_card()
        self.foreground(False)
        self.stage = "background clicks before reboot"
        self.background()
        self.queue_actions()
        self.trigger("reboot-alarm")
        self.background()
        self.stage = "real reboot"
        self.reboot()
        self.stage = "real idle alarm delivery"
        self.trigger("idle-alarm")
        self.background()
        self.idle()
        self.stage = "real Flutter reconciliation after reboot and Doze"
        self.foreground(True)
        self.verify_db(True, "cycle-1")
        # Two more actual background process/reconciliation cycles, alternating
        # the same two tasks; final state must be correct, not just task count.
        for cycle in (2, 3):
            self.stage = f"process death cycle {cycle}"
            self.foreground(cycle % 2 == 0)
            self.background()
            self.queue_actions()
            self.foreground(cycle % 2 == 1)
            self.verify_db(cycle % 2 == 1, f"cycle-{cycle}")
        self.note("real background RemoteViews actions reconciled to SQLite", clicks=60, cycles=3)
        require(native_error is None, "Native stress suite failed: " + str(native_error))
        self.result["status"] = "passed"

    def evidence(self):
        for name, args in (
            ("logcat.txt", ("logcat", "-d", "-v", "threadtime")),
            ("alarm.txt", ("shell", "dumpsys", "alarm")),
            ("notifications.txt", ("shell", "dumpsys", "notification", "--noredact")),
            ("deviceidle.txt", ("shell", "dumpsys", "deviceidle")),
            ("activity.txt", ("shell", "dumpsys", "activity", "activities")),
            ("memory.txt", ("shell", "dumpsys", "meminfo", PACKAGE)),
        ):
            try:
                self.file(name, *args, check=False, timeout=30)
            except Exception as exc:
                print("Evidence unavailable:", name, exc, flush=True)
        try:
            if self.emulator_verified:
                self.restore_power()
                adb("shell", "settings", "put", "global", "auto_time", "1", check=False)
                adb("shell", "settings", "put", "global", "auto_time_zone", "1", check=False)
        except Exception as exc:
            print("Power restoration unavailable", exc)
        (self.out / "result.json").write_text(json.dumps(self.result, indent=2) + "\n")
        print(json.dumps(self.result), flush=True)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("out", type=pathlib.Path)
    p.add_argument("target", type=pathlib.Path)
    p.add_argument("test", type=pathlib.Path)
    p.add_argument("api", type=int)
    p.add_argument("page", type=int)
    args = p.parse_args()
    test = Stress(args.out, args.target, args.test, args.api, args.page)
    try:
        test.run()
    except Exception as exc:
        test.result.update(failedStage=test.stage, error=str(exc))
        (args.out / "error.txt").write_text(traceback.format_exc())
        raise
    finally:
        test.evidence()


if __name__ == "__main__":
    main()
