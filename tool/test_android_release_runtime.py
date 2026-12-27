"""Regression tests for the real-device release UI selectors."""
import unittest
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
import xml.etree.ElementTree as ET

from android_release_runtime import PACKAGE, TASK, bounds, checkbox_for, find_label, notification_permission_required, parse_kernel_page_size, wait_for_package_service, ReleaseRuntime, launcher_anr_wait


def fixture():
    return ET.fromstring(f"""
      <hierarchy>
        <node package="{PACKAGE}" content-desc="Important Tasks (2)" clickable="true" bounds="[16,94][304,270]">
          <node package="{PACKAGE}" content-desc="" clickable="true" bounds="[23,158][67,202]" />
          <node package="{PACKAGE}" content-desc="{TASK}" clickable="true" bounds="[71,147][203,213]" />
          <node package="{PACKAGE}" content-desc="" clickable="true" bounds="[23,213][67,257]" />
        </node>
        <node package="{PACKAGE}" content-desc="Completed Tasks (0)" clickable="true" bounds="[16,574][304,630]" />
        <node package="com.android.launcher" content-desc="Completed Tasks (1)" clickable="true" bounds="[0,0][1,1]" />
      </hierarchy>
    """)


class RuntimeSelectorsTest(unittest.TestCase):
    def test_kernel_page_size_from_older_android_proc(self):
        for kb in (4, 16):
            self.assertEqual(parse_kernel_page_size(
                f"KernelPageSize:  {kb} kB\nMMUPageSize:     {kb} kB\nKernelPageSize: {kb} kB\n".encode()
            ), kb * 1024)
        for invalid in (b"", b"KernelPageSize: 4 kB\nKernelPageSize: 16 kB\n"):
            with self.assertRaises(RuntimeError):
                parse_kernel_page_size(invalid)

    def test_notification_permission_only_exists_since_api_33(self):
        for api in range(26, 37):
            self.assertEqual(notification_permission_required(api), api >= 33)
    def test_task_specific_checkbox(self):
        self.assertEqual(bounds(checkbox_for(fixture(), TASK)), (23, 158, 67, 202))

    def test_accessibility_named_checkbox(self):
        root = fixture()
        node = root.find(".//node[@content-desc='']")
        node.set("content-desc", "Mark complete: " + TASK)
        root.find(f".//node[@content-desc='{TASK}']").set("content-desc", "Edit task: " + TASK)
        self.assertIs(checkbox_for(root, TASK), node)
        self.assertIsNotNone(find_label(root, TASK))

    def test_cannot_match_system_ui_instead_of_app(self):
        self.assertIsNone(find_label(fixture(), "Completed Tasks (1)", clickable=True))
        self.assertIsNotNone(find_label(fixture(), "Completed Tasks (0)", clickable=True))

    def test_missing_task_fails_closed(self):
        with self.assertRaisesRegex(RuntimeError, "Task not visible"):
            checkbox_for(fixture(), "Not in the app")


class LauncherAnrTest(unittest.TestCase):
    def test_only_android_launcher_wait(self):
        root = ET.fromstring("""<hierarchy><node package="android" text="Pixel Launcher isn't responding"/>
          <node package="android" text="Wait" clickable="true" bounds="[1,1][100,100]"/></hierarchy>""")
        self.assertEqual(launcher_anr_wait(root).get("text"), "Wait")
        root[0].set("text", "Planner isn't responding")
        self.assertIsNone(launcher_anr_wait(root))
        root[0].set("text", "Pixel Launcher isn't responding")
        root[1].set("package", PACKAGE)
        self.assertIsNone(launcher_anr_wait(root))


class EmulatorPreflightTest(unittest.TestCase):
    @staticmethod
    def healthy_sample(pid):
        return [subprocess.CompletedProcess([], 0, b"1\n", b""),
                subprocess.CompletedProcess([], 0, str(pid).encode(), b""),
                subprocess.CompletedProcess([], 0, b"package:/system/framework/framework-res.apk", b"")]

    def test_requires_same_pid_three_times(self):
        samples = self.healthy_sample(100) + self.healthy_sample(101) * 3
        with patch("android_release_runtime.adb", side_effect=samples) as adb, \
             patch("android_release_runtime.time.sleep"):
            self.assertEqual(wait_for_package_service(), "101")
        self.assertEqual(adb.call_count, 12)

    def test_broken_package_service_fails_without_install(self):
        bad = self.healthy_sample(100)
        bad[-1] = subprocess.CompletedProcess([], 1, b"", b"Broken pipe (32)")
        with patch("android_release_runtime.adb", side_effect=bad) as adb, \
             patch("android_release_runtime.time.monotonic", side_effect=[0, 0, 100]), \
             patch("android_release_runtime.time.sleep"):
            with self.assertRaisesRegex(RuntimeError, "Emulator infrastructure"):
                wait_for_package_service()
        self.assertEqual(adb.call_count, 3)

    def test_failed_install_output_is_preserved(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            runtime = ReleaseRuntime(root, root/"fixture.apk", 16384)
            result = subprocess.CompletedProcess([], 1, b"Installing...\n", b"Broken pipe (32)")
            with patch("android_release_runtime.adb", return_value=result):
                with self.assertRaisesRegex(RuntimeError, "Broken pipe"):
                    runtime.command_file("install.txt", "install", "-r", "fixture.apk")
            self.assertIn(b"Broken pipe", (root/"install.txt").read_bytes())


if __name__ == "__main__":
    unittest.main()
