import struct
import unittest
from android_release_audit import (elf_alignments, manifest_checks, dex_removed_classes)

MANIFEST = """<manifest xmlns:android="http://schemas.android.com/apk/res/android"
 package="com.planner.app" android:versionName="1.0.0" android:versionCode="5">
 <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="36"/>
 <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
 <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
 <application android:allowBackup="false" android:usesCleartextTraffic="false"
 android:fullBackupContent="@xml/planner_backup_rules" android:dataExtractionRules="@xml/planner_data_extraction_rules">
 <activity android:name=".MainActivity" android:exported="true">
 <intent-filter><action android:name="android.intent.action.MAIN"/><category android:name="android.intent.category.LAUNCHER"/></intent-filter>
 </activity>
 <receiver android:name=".PlannerActionReceiver" android:exported="false"/>
 <receiver android:name=".ReminderReceiver" android:exported="false"/>
 <receiver android:name=".PlannerBootReceiver" android:exported="false"/>
 <receiver android:name=".PlannerWidgetProvider" android:exported="false"/>
 </application></manifest>"""


def dex_fixture(*, descriptor="Landroidx/work/impl/WorkDatabase_Impl;"):
    """Minimal DEX section layout for the parser's constructor regression."""
    data = bytearray(512)
    data[:8] = b"dex\n035\0"
    def u32(offset, value):
        struct.pack_into("<I", data, offset, value)
    # String, type, proto, method and class tables.
    for offset, size, start in [(56, 3, 112), (64, 2, 124),
                                (72, 1, 132), (88, 1, 144), (96, 1, 152)]:
        u32(offset, size)
        u32(offset + 4, start)
    cursor = 184
    for index, value in enumerate((descriptor, "V", "<init>")):
        encoded = value.encode()
        u32(112 + 4 * index, cursor)
        entry = bytes([len(encoded)]) + encoded + b"\0"
        data[cursor:cursor + len(entry)] = entry
        cursor += len(entry)
    u32(124, 0)
    u32(128, 1)
    struct.pack_into("<III", data, 132, 1, 1, 0)
    struct.pack_into("<HHI", data, 144, 0, 0, 2)
    u32(152, 0)      # class_idx
    u32(156, 1)      # public class
    u32(176, 280)    # class_data_off
    # 0 static/instance fields, one direct method if present, no virtual methods.
    data[280:284] = bytes([0, 0, 1, 0])
    data[284:290] = bytes([0, 0x81, 0x80, 0x04, 0xc0, 0x02])
    return data


class ReleaseAuditTest(unittest.TestCase):
    def test_removed_widget_library_gate(self):
        self.assertEqual(dex_removed_classes(dex_fixture()), ["Landroidx/work/impl/WorkDatabase_Impl;"])
        self.assertEqual(dex_removed_classes(dex_fixture(descriptor="Lcom/planner/app/MainActivity;")), [])

    def test_valid_manifest(self):
        self.assertEqual(manifest_checks(MANIFEST, "1.0.0", 5)["targetSdk"], 36)

    def test_sdk_regression_gate(self):
        with self.assertRaises(ValueError):
            manifest_checks(MANIFEST.replace('targetSdkVersion="36"', 'targetSdkVersion="35"'), "1.0.0", 5)
        with self.assertRaises(ValueError):
            manifest_checks(MANIFEST.replace('minSdkVersion="26"', 'minSdkVersion="27"'), "1.0.0", 5)

    def test_permission_gate(self):
        with self.assertRaisesRegex(ValueError, "Unexpected permissions"):
            manifest_checks(MANIFEST.replace("<application", '<uses-permission android:name="android.permission.INTERNET"/><application'), "1.0.0", 5)

    def test_export_gate(self):
        with self.assertRaisesRegex(ValueError, "receiver"):
            manifest_checks(MANIFEST.replace('PlannerActionReceiver" android:exported="false"', 'PlannerActionReceiver" android:exported="true"'), "1.0.0", 5)

    def test_system_protected_library_receiver(self):
        service = '<receiver android:name="androidx.profileinstaller.ProfileInstallReceiver" android:exported="true" android:permission="android.permission.DUMP"/>'
        xml = MANIFEST.replace("</application>", service + "</application>")
        manifest_checks(xml, "1.0.0", 5)
        with self.assertRaisesRegex(ValueError, "Unexpected exported"):
            manifest_checks(xml.replace("DUMP", "INTERNET"), "1.0.0", 5)

    def test_removed_library_component_gate(self):
        with self.assertRaisesRegex(ValueError, "Unused library component"):
            manifest_checks(MANIFEST.replace("</application>", '<service android:name="androidx.work.Worker" android:exported="false"/></application>'), "1.0.0", 5)
        with self.assertRaisesRegex(ValueError, "Unexpected permissions"):
            manifest_checks(MANIFEST.replace("<application", '<uses-permission android:name="android.permission.WAKE_LOCK"/><application'), "1.0.0", 5)

    def test_foreground_permission_gate(self):
        with self.assertRaisesRegex(ValueError, "Unexpected permissions"):
            manifest_checks(MANIFEST.replace("<application", '<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/><application'), "1.0.0", 5)

    def test_security_regressions(self):
        cases = [
            (MANIFEST.replace('PlannerWidgetProvider" android:exported="false"', 'PlannerWidgetProvider" android:exported="true"'), "receiver"),
            (MANIFEST.replace(".PlannerActionReceiver", "other.PlannerActionReceiver"), "receiver"),
            (MANIFEST.replace('android:allowBackup="false"', 'android:allowBackup="true"'), "Backup"),
            (MANIFEST.replace('@xml/planner_data_extraction_rules', '@xml/other'), "backup"),
            (MANIFEST.replace('android:usesCleartextTraffic="false"', 'android:usesCleartextTraffic="true"'), "Cleartext"),
            (MANIFEST.replace('<application ', '<application android:debuggable="true" '), "Debug"),
            (MANIFEST.replace('</application>', '<profileable android:shell="true"/></application>'), "profileable"),
            (MANIFEST.replace('</application>', '<receiver android:name=".Other"><intent-filter/></receiver></application>'), "Implicit"),
            (MANIFEST.replace('</application>', '<receiver android:name=".StressQaReceiver" android:exported="false"/></application>'), "Unexpected component"),
            (MANIFEST.replace('android.intent.action.MAIN', 'android.intent.action.VIEW'), "launcher intent"),
            (MANIFEST.replace('</application>', '<provider android:name=".Provider" android:exported="false" android:grantUriPermissions="true"/></application>'), "URI grant"),
        ]
        for xml, message in cases:
            with self.subTest(message=message):
                with self.assertRaisesRegex(ValueError, message):
                    manifest_checks(xml, "1.0.0", 5)

    def test_alignment(self):
        elf = bytearray(120)
        elf[:6] = b"\x7fELF\x02\x01"
        struct.pack_into("<H", elf, 18, 183)
        struct.pack_into("<Q", elf, 32, 64)
        struct.pack_into("<HH", elf, 54, 56, 1)
        struct.pack_into("<IIQQQQQQ", elf, 64, 1, 5, 0, 0, 0, 0, 0, 16384)
        self.assertEqual(elf_alignments(elf, 183), [16384])
        struct.pack_into("<Q", elf, 112, 4096)
        with self.assertRaisesRegex(ValueError, "16 KB"):
            elf_alignments(elf, 183)


if __name__ == "__main__":
    unittest.main()
