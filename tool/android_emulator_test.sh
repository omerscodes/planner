#!/usr/bin/env bash
# CI-only: uses an empty, disposable emulator, never someone's device.
set -euo pipefail
source_root="$(cd "$(dirname "$0")/.." && pwd)"
app="$1"
out="$2"
mkdir -p "$out"
trap 'adb logcat -d -t 2000 >"$out/logcat.txt" || true' EXIT
adb install -r "$app/build/app/outputs/flutter-apk/app-debug.apk"
adb shell am start -W -n com.planner.app/.MainActivity | tee "$out/launch.txt"
# Wait for the seeded Flutter home, not merely for the Activity to start.
wait_for_home() {
  for attempt in $(seq 1 18); do
    adb shell uiautomator dump /sdcard/planner-window.xml >/dev/null 2>&1 || true
    adb pull /sdcard/planner-window.xml "$out/window.xml" >/dev/null 2>&1 || true
    if grep -q 'Important Tasks' "$out/window.xml" 2>/dev/null &&
       { grep -q 'Daily Tasks' "$out/window.xml" 2>/dev/null || grep -q 'Welcome to Planner' "$out/window.xml" 2>/dev/null; } &&
       adb shell pidof com.planner.app >/dev/null; then
      return 0
    fi
    sleep 2
  done
  echo "Flutter home did not become visible"
  adb exec-out screencap -p > "$out/launch-failed.png"
  return 1
}
wait_for_home
adb exec-out screencap -p > "$out/first-launch.png"
adb shell am force-stop com.planner.app
rm -f "$out/window.xml"
adb shell rm -f /sdcard/planner-window.xml
adb shell am start -W -n com.planner.app/.MainActivity | tee "$out/relaunch.txt"
wait_for_home
adb exec-out screencap -p > "$out/relaunch.png"
# Exercise accessibility nodes exported by the actual Flutter Android host.
ui_status=0
python3 "$(dirname "$0")/android_accessibility_test.py" "$out/accessibility" || ui_status=1
python3 "$(dirname "$0")/android_usability_test.py" "$out/usability" || ui_status=1
# The release-shaped Flutter APK and Gradle instrumented APK may have different
# debug certificates. Uninstall ONLY on this disposable CI emulator to allow
# connectedDebugAndroidTest to install its own isolated fixtures.
adb shell am force-stop com.planner.app
adb uninstall com.planner.app
cd "$app/android"
./gradlew :app:connectedDebugAndroidTest --stacktrace | tee "$out/native-tests.txt"
python3 "$source_root/tool/ci_evidence.py" native "$app/build/app/outputs/androidTest-results/connected"

# Do not hide either UI failure, even when native integration succeeds.
exit "$ui_status"
