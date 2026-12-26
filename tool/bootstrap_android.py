#!/usr/bin/env python3
"""Merge the Planner sources into a freshly generated Flutter project (Android).

usage: bootstrap_android.py <planner_src_dir> <flutter_app_dir>
Idempotent: safe to run twice.
"""
import pathlib
import re
import shutil
import sys

APP_ID = "com.planner.app"

src = pathlib.Path(sys.argv[1])
app = pathlib.Path(sys.argv[2])


def copy_dir(a: pathlib.Path, b: pathlib.Path) -> None:
    shutil.copytree(a, b, dirs_exist_ok=True)


# 1) Dart side -------------------------------------------------------------
for name in ("lib", "test", "assets"):
    target = app / name
    if target.exists():
        shutil.rmtree(target)
    copy_dir(src / name, target)
for name in ("pubspec.yaml", "analysis_options.yaml"):
    shutil.copy(src / name, app / name)
# If committed, the app's lockfile is the only authoritative dependency graph.
# Discard the fresh template's unrelated lockfile.
lock = app / "pubspec.lock"
if (src / "pubspec.lock").exists():
    shutil.copy(src / "pubspec.lock", lock)
elif lock.exists():
    lock.unlink()

# 2) Android sources -------------------------------------------------------
main = app / "android/app/src/main"
for pattern in ("kotlin/**/MainActivity.kt", "java/**/MainActivity.*"):
    for f in main.glob(pattern):
        f.unlink()  # template activity lives in another package
copy_dir(src / "android/app/src/main/kotlin", main / "kotlin")
# Flutter's generated template supplies Flutter-logo density PNGs. Planner's
# adaptive icon covers all supported Android versions, but these otherwise
# survive as unused fallback artwork in the APK/AAB. Remove the template
# drawables and install Planner's own unqualified fallback too.
for f in (main / "res").glob("mipmap-*/ic_launcher.png"):
    f.unlink()
copy_dir(src / "android/app/src/main/res", main / "res")
# Flutter generates Gradle files afresh, so copy and attach our small
# release-only R8 rule file rather than relying on a developer's local project.
shutil.copy(src / "android/app/planner-proguard-rules.pro",
            app / "android/app/planner-proguard-rules.pro")
release = src / "android/app/src/release"
if release.is_dir():
    copy_dir(release, app / "android/app/src/release")
tests = src / "android/app/src/androidTest"
if tests.is_dir():
    copy_dir(tests, app / "android/app/src/androidTest")

# 3) Gradle ----------------------------------------------------------------
gradle = next(
    (p for p in (app / "android/app/build.gradle.kts", app / "android/app/build.gradle") if p.exists()),
    None,
)
if gradle is None:
    sys.exit("app/build.gradle(.kts) not found")
text = gradle.read_text()
text = re.sub(r"""(namespace\s*=?\s*)(["'])[^"']*\2""", rf'\1"{APP_ID}"', text)
text = re.sub(r"""(applicationId\s*=?\s*)(["'])[^"']*\2""", rf'\1"{APP_ID}"', text)
text = re.sub(r"(minSdk(?:Version)?\s*=?\s*)(?:flutter\.minSdkVersion|\d+)", r"\g<1>26", text)
# Keep the current Flutter SDK when it exceeds 36; pin the minimum target
# for the verified Android release rather than relying on an older template.
for field in ("compileSdk", "targetSdk"):
    pattern = rf"({field}(?:Version)?\s*=?\s*)(?:flutter\.{field}Version|\d+)"
    def bump(match):
        old = match.group(0)[len(match.group(1)):]
        return match.group(1) + str(max(36, int(old))) if old.isdigit() else match.group(1) + "maxOf(36, " + old + ")" if gradle.suffix == ".kts" else match.group(1) + "Math.max(36, " + old + ")"
    if "maxOf(36, flutter." + field + "Version)" not in text and "Math.max(36, flutter." + field + "Version)" not in text:
        text, n = re.subn(pattern, bump, text, count=1)
        if n != 1:
            sys.exit(f"{field} not found in Flutter template")
if "androidx.test.runner.AndroidJUnitRunner" not in text:
    runner = ('testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"'
              if gradle.suffix == ".kts" else 'testInstrumentationRunner "androidx.test.runner.AndroidJUnitRunner"')
    text, n = re.subn(r"(defaultConfig\s*\{)", rf"\1\n        {runner}", text, count=1)
    if n != 1:
        sys.exit("defaultConfig not found")
# The app directly uses core's Java-compatible APIs, not KTX extensions.
# Keep the exact reviewed version; KTX may still be needed transitively.
text = text.replace('androidx.core:core-ktx:1.13.1', 'androidx.core:core:1.13.1')
if "androidx.core:core:" not in text:
    kts = gradle.suffix == ".kts"
    dep = 'implementation("androidx.core:core:1.13.1")' if kts else "implementation 'androidx.core:core:1.13.1'"
    m = re.search(r"^dependencies\s*\{", text, re.M)
    if m:
        text = text[: m.end()] + f"\n    {dep}" + text[m.end():]
    else:
        text += f"\n\ndependencies {{\n    {dep}\n}}\n"
if "androidx.test.ext:junit" not in text:
    deps = ("androidx.test:runner:1.6.2", "androidx.test.ext:junit:1.2.1", "androidx.test:rules:1.6.1")
    lines = "\n".join(
        f'    androidTestImplementation("{d}")' if gradle.suffix == ".kts"
        else f"    androidTestImplementation '{d}'" for d in deps
    )
    text += "\n\ndependencies {\n" + lines + "\n}\n"
# Never use Flutter's template debug signing config for a release. The four
# credentials are supplied at build time; no password or keystore is committed.
if "PLANNER_RELEASE_SIGNING" not in text:
    if gradle.suffix == ".kts":
        setup = """
// PLANNER_RELEASE_SIGNING
val plannerSigningNames = listOf("PLANNER_SIGNING_KEYSTORE", "PLANNER_SIGNING_STORE_PASSWORD",
    "PLANNER_SIGNING_KEY_ALIAS", "PLANNER_SIGNING_KEY_PASSWORD")
val plannerSigningReady = plannerSigningNames.all { !System.getenv(it).isNullOrBlank() }
"""
        config = """
    signingConfigs {
        create("plannerRelease") {
            if (plannerSigningReady) {
                storeFile = file(System.getenv("PLANNER_SIGNING_KEYSTORE"))
                storePassword = System.getenv("PLANNER_SIGNING_STORE_PASSWORD")
                keyAlias = System.getenv("PLANNER_SIGNING_KEY_ALIAS")
                keyPassword = System.getenv("PLANNER_SIGNING_KEY_PASSWORD")
            }
        }
    }
"""
        replacement = 'signingConfig = signingConfigs.getByName("plannerRelease")'
        guard = """
// Fail even direct Gradle/Flutter release builds when signing is absent.
tasks.matching { it.name in setOf("validateSigningRelease", "packageRelease",
    "packageReleaseBundle", "signReleaseBundle", "bundleRelease", "assembleRelease") }.configureEach {
    doFirst { check(plannerSigningReady) { "Planner release requires explicit signing credentials" } }
}
"""
    else:
        setup = """
// PLANNER_RELEASE_SIGNING
def plannerSigningNames = ["PLANNER_SIGNING_KEYSTORE", "PLANNER_SIGNING_STORE_PASSWORD",
    "PLANNER_SIGNING_KEY_ALIAS", "PLANNER_SIGNING_KEY_PASSWORD"]
def plannerSigningReady = plannerSigningNames.every { System.getenv(it)?.trim() }
"""
        config = """
    signingConfigs {
        plannerRelease {
            if (plannerSigningReady) {
                storeFile file(System.getenv("PLANNER_SIGNING_KEYSTORE"))
                storePassword System.getenv("PLANNER_SIGNING_STORE_PASSWORD")
                keyAlias System.getenv("PLANNER_SIGNING_KEY_ALIAS")
                keyPassword System.getenv("PLANNER_SIGNING_KEY_PASSWORD")
            }
        }
    }
"""
        replacement = 'signingConfig signingConfigs.plannerRelease'
        guard = """
tasks.matching { it.name in ["validateSigningRelease", "packageRelease",
    "packageReleaseBundle", "signReleaseBundle", "bundleRelease", "assembleRelease"] }.configureEach {
    doFirst { if (!plannerSigningReady) throw new GradleException("Planner release requires explicit signing credentials") }
}
"""
    text, count = re.subn(r"(?m)^android\s*\{", lambda m: setup + m.group(0) + "\n" + config, text, count=1)
    if count != 1:
        sys.exit("Android Gradle block not found")
    pattern = r"""signingConfig\s*(?:=\s*)?signingConfigs(?:\.getByName\(["']debug["']\)|\.debug)"""
    text, count = re.subn(pattern, replacement, text, count=1)
    if count != 1:
        sys.exit("Expected Flutter template debug signing assignment not found; inspect Gradle")
    text += "\n" + guard
if "planner-proguard-rules.pro" not in text:
    rule = ('proguardFiles("planner-proguard-rules.pro")' if gradle.suffix == ".kts"
            else "proguardFiles 'planner-proguard-rules.pro'")
    text, count = re.subn(r"(?m)^(\s*release\s*\{)",
                          lambda m: m.group(0) + "\n            " + rule,
                          text, count=1)
    if count != 1:
        sys.exit("Release buildType not found; cannot attach Planner R8 rules")
gradle.write_text(text)

# 4) Manifest --------------------------------------------------------------
manifest = main / "AndroidManifest.xml"
m = manifest.read_text()
perms = [
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.RECEIVE_BOOT_COMPLETED",
]
for perm in perms:
    if perm not in m:
        m = re.sub(r"(<manifest[^>]*>)", rf'\1\n    <uses-permission android:name="{perm}" />', m, count=1)
m = re.sub(r'android:(?:allowBackup|dataExtractionRules|fullBackupContent)="[^"]*"', '', m)
m = re.sub(r'(<application\b)', r'\1 android:allowBackup="false" android:fullBackupContent="@xml/planner_backup_rules" android:dataExtractionRules="@xml/planner_data_extraction_rules"', m, count=1)
m = re.sub(r'android:label="[^"]*"', 'android:label="Planner"', m, count=1)
if ".ReminderReceiver" not in m:
    m = m.replace("</application>", '    <receiver android:name=".ReminderReceiver" android:exported="false" />\n    </application>', 1)
if ".PlannerWidgetProvider" not in m:
    receivers = """
        <receiver android:name=".PlannerWidgetProvider" android:exported="false">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
            </intent-filter>
            <meta-data android:name="android.appwidget.provider"
                android:resource="@xml/planner_widget_info" />
        </receiver>
        <receiver android:name=".PlannerActionReceiver" android:exported="false" />
        <receiver android:name=".PlannerBootReceiver" android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.TIME_SET" />
                <action android:name="android.intent.action.TIMEZONE_CHANGED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
            </intent-filter>
        </receiver>
    """
    m = m.replace("</application>", receivers + "</application>", 1)
# Also repair a previously generated template; do not leave a public widget receiver.
m = re.sub(r'(<receiver\b[^>]*android:name="(?:com\.planner\.app)?\.PlannerWidgetProvider"[^>]*android:exported=")true(")', r'\1false\2', m)
m = re.sub(r'(<receiver\b[^>]*android:exported=")true("[^>]*android:name="(?:com\.planner\.app)?\.PlannerWidgetProvider")', r'\1false\2', m)
for action in ("TIME_SET", "TIMEZONE_CHANGED", "MY_PACKAGE_REPLACED"):
    tag = f'<action android:name="android.intent.action.{action}" />'
    if tag not in m:
        boot = '<action android:name="android.intent.action.BOOT_COMPLETED" />'
        m = m.replace(boot, boot + "\n                " + tag, 1)
if 'android:name=".MainActivity"' not in m:
    sys.exit("manifest activity is not .MainActivity; check the template")
manifest.write_text(m)
print("bootstrap ok:", APP_ID)
