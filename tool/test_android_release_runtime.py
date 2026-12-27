"""Regression tests for the real-device release UI selectors."""
import unittest
import xml.etree.ElementTree as ET

from android_release_runtime import PACKAGE, TASK, bounds, checkbox_for, find_label, notification_permission_required, parse_kernel_page_size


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


if __name__ == "__main__":
    unittest.main()
