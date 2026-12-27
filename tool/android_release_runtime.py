#!/usr/bin/env python3
"""Exercise the exact bundle-derived, non-debuggable APK on a disposable emulator."""
import argparse
import hashlib
import json
import pathlib
import re
import subprocess
import time
import traceback
import xml.etree.ElementTree as ET

PACKAGE = "com.planner.app"
ACTIVITY = PACKAGE + "/.MainActivity"
DUMP = "/sdcard/planner-release.xml"
TASK = "Submit project proposal"


def adb(*args, check=True, timeout=45):
    result = subprocess.run(["adb", *args], stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, timeout=timeout)
    if check and result.returncode:
        raise RuntimeError(f"adb {' '.join(args[:4])} failed: "
                           f"{result.stderr.decode(errors='replace').strip()}")
    return result


def parse_kernel_page_size(smaps):
    # /proc/self/smaps exposes actual kernel page size on older Android
    # versions whose toybox does not include getconf.
    sizes = {int(n) * 1024 for n in re.findall(rb"^KernelPageSize:\s+(\d+) kB\s*$", smaps, re.M)}
    if len(sizes) != 1:
        raise RuntimeError(f"Could not determine unambiguous kernel page size: {sizes}")
    return sizes.pop()


def read_page_size():
    result = adb("shell", "getconf", "PAGE_SIZE", check=False)
    if result.returncode == 0 and result.stdout.strip().isdigit():
        return int(result.stdout.strip())
    return parse_kernel_page_size(adb("shell", "cat", "/proc/self/smaps").stdout)


def notification_permission_required(api):
    return api >= 33


def label(node):
    return " ".join(node.get(key, "") for key in ("text", "content-desc")).strip()


def bounds(node):
    values = tuple(map(int, re.findall(r"\d+", node.get("bounds", ""))))
    return values if len(values) == 4 else (0, 0, 0, 0)


def app_nodes(root):
    return [n for n in root.iter("node") if n.get("package") == PACKAGE]


def find_label(root, text, clickable=False):
    return next((n for n in app_nodes(root) if label(n) in (text, "Edit task: " + text)
                 and (not clickable or n.get("clickable") == "true")), None)


def checkbox_for(root, title):
    # Accessibility-enabled builds expose precise, task-specific targets.
    named = next((n for n in app_nodes(root)
                  if n.get("clickable") == "true" and
                  label(n) in ("Mark complete: " + title, "Mark incomplete: " + title)), None)
    if named is not None:
        return named
    # Legacy fallback for older APKs used by the upgrade regression only.
    task = find_label(root, title)
    if task is None:
        raise RuntimeError(f"Task not visible: {title}")
    x1, y1, _, y2 = bounds(task)
    candidates = []
    for node in app_nodes(root):
        a, b, c, d = bounds(node)
        if (node.get("clickable") == "true" and not label(node)
                and 0 <= a < c <= x1 and b < d and y1 <= (b+d)/2 <= y2):
            candidates.append(node)
    if not candidates:
        raise RuntimeError(f"No checkbox adjacent to {title}")
    return max(candidates, key=lambda n: bounds(n)[2])


def wait_for_package_service(timeout=90, interval=5):
    """Wait for actual package-manager readiness before touching the test APK.

    sys.boot_completed alone can become true while system_server is restarting.
    Require three consecutive healthy samples of the *same* system process.
    A broken/emulator service is a real infrastructure failure, not a pass.
    """
    deadline = time.monotonic() + timeout
    stable_pid, consecutive = None, 0
    while time.monotonic() < deadline:
        try:
            boot = adb("shell", "getprop", "sys.boot_completed", check=False, timeout=10)
            pid = adb("shell", "pidof", "system_server", check=False, timeout=10)
            package = adb("shell", "pm", "path", "android", check=False, timeout=10)
            value = pid.stdout.strip()
            healthy = (boot.returncode == pid.returncode == package.returncode == 0
                       and boot.stdout.strip() == b"1" and value.isdigit()
                       and package.stdout.strip().startswith(b"package:"))
            if healthy:
                consecutive = consecutive + 1 if value == stable_pid else 1
                stable_pid = value
                if consecutive >= 3:
                    print(f"Package service ready; stable system_server PID {value.decode()}", flush=True)
                    return value.decode()
            else:
                stable_pid, consecutive = None, 0
        except subprocess.TimeoutExpired:
            stable_pid, consecutive = None, 0
        time.sleep(interval)
    raise RuntimeError("Emulator infrastructure: Android package service did not become stable before APK installation")


def launcher_anr_wait(root):
    # Only the reproduced Android-owned Pixel Launcher dialog, not any
    # Planner or unknown-process failure. CI emulator only.
    nodes = [n for n in root.iter("node") if n.get("package") == "android"]
    if not any(label(n) == "Pixel Launcher isn't responding" for n in nodes):
        return None
    return next((n for n in nodes if label(n) == "Wait" and n.get("clickable") == "true"), None)


class ReleaseRuntime:
    def __init__(self, out, apk, expected, expected_api=None):
        self.out = out
        self.apk = apk
        self.expected = expected
        self.expected_api = expected_api
        self.out.mkdir(parents=True, exist_ok=True)
        self.stage = "setup"
        self.launcher_anr_waits = 0
        self.result = {"status": "failed", "apk": apk.name,
                       "expectedPageSize": expected, "taskCompletionPersisted": False}

    def command_file(self, name, *args, check=True, timeout=45):
        # Persist the failing command's actual output before propagating failure.
        result = adb(*args, check=False, timeout=timeout)
        (self.out / name).write_bytes(result.stdout + result.stderr)
        if check and result.returncode:
            raise RuntimeError(f"adb {' '.join(args[:4])} failed: "
                               f"{(result.stdout + result.stderr).decode(errors='replace').strip()}")
        return result

    def shot(self, name):
        image = adb("exec-out", "screencap", "-p").stdout
        if not image.startswith(b"\x89PNG\r\n\x1a\n"):
            raise RuntimeError("Device did not return a screenshot")
        (self.out / (name + ".png")).write_bytes(image)

    def hierarchy(self):
        adb("shell", "rm", "-f", DUMP)
        dump = adb("shell", "uiautomator", "dump", DUMP, check=False, timeout=25)
        with (self.out / "uiautomator.log").open("ab") as f:
            f.write(dump.stdout + dump.stderr + b"\n")
        data = adb("shell", "cat", DUMP).stdout
        (self.out / "last-window.xml").write_bytes(data)
        return ET.fromstring(data)

    def wait_for(self, *labels, timeout=75):
        deadline = time.monotonic() + timeout
        observed = []
        while time.monotonic() < deadline:
            try:
                root = self.hierarchy()
                observed = [label(n) for n in app_nodes(root) if label(n)]
                crash = adb("logcat", "-b", "crash", "-d", "-t", "120", check=False).stdout.decode(errors="replace")
                if re.search(r"Process: " + re.escape(PACKAGE) + r", PID:", crash):
                    raise RuntimeError("Planner reported a fatal Android startup/runtime crash")
                if any("Planner could not start" in s for s in observed):
                    raise RuntimeError(f"Planner reported a startup error: {observed}")
                window_wait = launcher_anr_wait(root)
                if (window_wait is not None and self.launcher_anr_waits < 1 and
                        adb("shell", "pidof", PACKAGE, check=False).stdout.strip()):
                    self.launcher_anr_waits += 1
                    self.result["pixelLauncherAnrWaits"] = self.launcher_anr_waits
                    (self.out / "pixel-launcher-anr.xml").write_bytes(ET.tostring(root))
                    self.shot("pixel-launcher-anr")
                    self.tap(window_wait)
                    print("CI-only Pixel Launcher ANR dialog observed; selected Wait once. "
                          "Planner assertions still required.", flush=True)
                    time.sleep(1)
                    continue
                if all(any(s in actual for actual in observed) for s in labels):
                    if adb("shell", "pidof", PACKAGE, check=False).stdout.strip():
                        (self.out / (self.stage + ".xml")).write_bytes(ET.tostring(root))
                        return root
            except (ET.ParseError, subprocess.TimeoutExpired) as exc:
                print(f"UI hierarchy unavailable: {exc}", flush=True)
            except RuntimeError as exc:
                if "Planner reported" in str(exc):
                    raise
                print(f"UI hierarchy unavailable: {exc}", flush=True)
            time.sleep(1)
        raise RuntimeError(f"{self.stage}: expected {labels}; observed app labels {observed}")

    def launch(self, stage):
        self.stage = stage
        result = self.command_file(stage + "-launch.txt", "shell", "am", "start",
                                   "-W", "-n", ACTIVITY)
        launch = result.stdout.decode(errors="replace")
        print(launch, flush=True)
        if "Status: ok" not in launch or "Error:" in launch:
            raise RuntimeError(f"Activity launch unsuccessful: {launch}")
        root = self.wait_for("Important Tasks")
        keep = find_label(root, "Keep examples", clickable=True)
        if keep is not None:
            self.tap(keep)
        return self.wait_for("Important Tasks", "Daily Tasks")

    def tap(self, node):
        if node is None:
            raise RuntimeError("Expected visible app control not found")
        a, b, c, d = bounds(node)
        if a >= c or b >= d:
            raise RuntimeError("Cannot tap an invisible control")
        adb("shell", "input", "tap", str((a+c)//2), str((b+d)//2))

    def open_completed(self, root, stage):
        self.stage = stage
        self.tap(find_label(root, "Completed Tasks (1)", clickable=True))
        completed = self.wait_for("Clear non-recurring", TASK)
        if find_label(completed, TASK) is None:
            raise RuntimeError("The specifically completed task is absent")
        self.shot(stage)

    def run(self):
        page = read_page_size()
        self.result["pageSize"] = page
        self.result["api"] = int(adb("shell", "getprop", "ro.build.version.sdk").stdout.strip())
        if page != self.expected:
            raise RuntimeError(f"Wrong emulator page size: {page}; expected {self.expected}")
        if self.expected_api is not None and self.result["api"] != self.expected_api:
            raise RuntimeError(f"Wrong emulator API: {self.result['api']}; expected {self.expected_api}")
        self.result["apkSha256"] = hashlib.sha256(self.apk.read_bytes()).hexdigest()
        print(f"Testing API {self.result['api']}, page size {page}", flush=True)
        self.stage = "emulator-preflight"
        self.result["preflightSystemServerPid"] = wait_for_package_service()
        self.command_file("preinstall-crash.txt", "logcat", "-b", "crash", "-d",
                          check=False, timeout=20)
        self.stage = "install"
        self.command_file("install.txt", "install", "-r", str(self.apk), timeout=120)
        if notification_permission_required(self.result["api"]):
            adb("shell", "pm", "grant", PACKAGE, "android.permission.POST_NOTIFICATIONS")
        adb("shell", "input", "keyevent", "KEYCODE_WAKEUP")
        adb("shell", "wm", "dismiss-keyguard", check=False)
        adb("shell", "settings", "put", "system", "screen_off_timeout", "600000")
        adb("logcat", "-c", check=False)
        adb("logcat", "-b", "crash", "-c", check=False)
        root = self.launch("cold-home")
        root = self.wait_for("Completed Tasks (0)", TASK)
        self.shot("cold-home")
        self.stage = "external-access"
        access = self.command_file("private-storage-probe.txt", "shell", "run-as", PACKAGE, "id", check=False)
        if access.returncode == 0 or "not debuggable" not in (access.stdout + access.stderr).decode(errors="replace").lower():
            raise RuntimeError("Could not establish release private-storage run-as denial")
        self.result["runAsRejected"] = True
        # A different UID must not invoke the private checkbox receiver directly.
        self.command_file("external-broadcast-probe.txt", "shell", "am", "broadcast",
                          "-n", PACKAGE + "/.PlannerActionReceiver", "-a",
                          PACKAGE + ".action.TOGGLE", "--es", "task_id", "t_seed_1", check=False)
        # Force re-read of the journal so even a background-only change is caught.
        adb("shell", "am", "force-stop", PACKAGE)
        root = self.launch("external-access-restart")
        root = self.wait_for("Completed Tasks (0)", TASK)
        self.result["externalToggleDidNotChangeTask"] = True
        self.stage = "complete-task"
        self.tap(checkbox_for(root, TASK))
        root = self.wait_for("Completed Tasks (1)")
        if find_label(root, TASK) is not None:
            raise RuntimeError("Completed task still appears in open list")
        self.open_completed(root, "completed-before-restart")
        # The process must be stopped, not simply navigate back in memory.
        self.stage = "force-stop"
        adb("shell", "am", "force-stop", PACKAGE)
        if adb("shell", "pidof", PACKAGE, check=False).stdout.strip():
            raise RuntimeError("Application process survived force-stop")
        root = self.launch("restart-home")
        root = self.wait_for("Completed Tasks (1)")
        if find_label(root, TASK) is not None:
            raise RuntimeError("Task completion was lost after process death")
        self.shot("restart-home")
        self.open_completed(root, "completed-after-restart")
        self.result.update(status="passed", taskCompletionPersisted=True,
                           completedTask=TASK)
        print("Release task completion persisted after force-stop and relaunch.", flush=True)

    def evidence(self):
        # Collect before the emulator runner terminates the device, including
        # a screenshot and crash logs even when the first UI stage fails.
        for name, args in (
            ("logcat.txt", ("logcat", "-d", "-v", "threadtime")),
            ("crash.txt", ("logcat", "-b", "crash", "-d", "-v", "threadtime")),
            ("activity.txt", ("shell", "dumpsys", "activity", "activities")),
            ("window.txt", ("shell", "dumpsys", "window")),
            ("package.txt", ("shell", "dumpsys", "package", PACKAGE)),
        ):
            try:
                self.command_file(name, *args, check=False, timeout=20)
            except Exception as exc:
                print(f"Diagnostic {name} unavailable: {exc}", flush=True)
        try:
            self.shot("final")
        except Exception as exc:
            print(f"Final screenshot unavailable: {exc}", flush=True)
        (self.out / "result.json").write_text(json.dumps(self.result, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("out", type=pathlib.Path)
    parser.add_argument("apk", type=pathlib.Path)
    parser.add_argument("page_size", type=int, choices=(4096, 16384))
    parser.add_argument("--api", type=int, help="Require the selected emulator API level")
    args = parser.parse_args()
    test = ReleaseRuntime(args.out, args.apk.resolve(), args.page_size, args.api)
    try:
        test.run()
    except Exception as exc:
        test.result.update(failedStage=test.stage, error=str(exc))
        (test.out / "error.txt").write_text(traceback.format_exc())
        raise
    finally:
        test.evidence()


if __name__ == "__main__":
    main()
