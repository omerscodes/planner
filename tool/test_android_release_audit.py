import struct
import unittest
from android_release_audit import elf_alignments, manifest_checks

MANIFEST = """<manifest xmlns:android="http://schemas.android.com/apk/res/android"
 package="com.planner.app" android:versionName="1.0.0" android:versionCode="5">
 <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="36"/>
 <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
 <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
 <application android:allowBackup="false" android:usesCleartextTraffic="false">
 <activity android:name=".MainActivity" android:exported="true"/>
 <receiver android:name=".PlannerActionReceiver" android:exported="false"/>
 <receiver android:name=".ReminderReceiver" android:exported="false"/>
 <receiver android:name=".PlannerBootReceiver" android:exported="false"/>
 <receiver android:name=".PlannerWidgetProvider" android:exported="true"/>
 </application></manifest>"""


class ReleaseAuditTest(unittest.TestCase):
    def test_valid_manifest(self):
        self.assertEqual(manifest_checks(MANIFEST, "1.0.0", 5)["targetSdk"], 36)

    def test_permission_gate(self):
        with self.assertRaisesRegex(ValueError, "Unexpected permissions"):
            manifest_checks(MANIFEST.replace("<application", '<uses-permission android:name="android.permission.INTERNET"/><application'), "1.0.0", 5)

    def test_export_gate(self):
        with self.assertRaisesRegex(ValueError, "receiver"):
            manifest_checks(MANIFEST.replace('PlannerActionReceiver" android:exported="false"', 'PlannerActionReceiver" android:exported="true"'), "1.0.0", 5)

    def test_system_protected_library_service(self):
        service = '<service android:name="androidx.work.impl.background.systemjob.SystemJobService" android:exported="true" android:permission="android.permission.BIND_JOB_SERVICE"/>'
        xml = MANIFEST.replace("</application>", service + "</application>")
        manifest_checks(xml, "1.0.0", 5)
        with self.assertRaisesRegex(ValueError, "Unexpected exported"):
            manifest_checks(xml.replace("BIND_JOB_SERVICE", "INTERNET"), "1.0.0", 5)

    def test_foreground_permission_gate(self):
        with self.assertRaisesRegex(ValueError, "Unexpected permissions"):
            manifest_checks(MANIFEST.replace("<application", '<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/><application'), "1.0.0", 5)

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
