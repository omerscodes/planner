#!/usr/bin/env bash
# CI-only: intentionally installs and uninstalls on an isolated emulator.
set -euo pipefail
flutter_apk="$1"
native_apks="$2"
out="$3"
mkdir -p "$out"
trap 'adb logcat -d -t 2000 >"$out/logcat.txt" || true' EXIT
wait_for_home() {
  rm -f "$out/window.xml"
  for attempt in $(seq 1 18); do
    adb shell rm -f /sdcard/planner-window.xml
    adb shell uiautomator dump /sdcard/planner-window.xml >/dev/null 2>&1 || true
    adb pull /sdcard/planner-window.xml "$out/window.xml" >/dev/null 2>&1 || true
    if grep -q 'Important Tasks' "$out/window.xml" 2>/dev/null &&
       { grep -q 'Daily Tasks' "$out/window.xml" 2>/dev/null || grep -q 'Welcome to Planner' "$out/window.xml" 2>/dev/null; } &&
       adb shell pidof com.planner.app >/dev/null; then
      return 0
    fi
    sleep 2
  done
  adb exec-out screencap -p > "$out/launch-failed.png"
  return 1
}
adb install "$flutter_apk"
adb shell am start -W -n com.planner.app/.MainActivity | tee "$out/cold-launch.txt"
wait_for_home
adb exec-out screencap -p > "$out/first-launch.png"
adb shell dumpsys meminfo com.planner.app > "$out/foreground-memory.txt"
adb shell dumpsys gfxinfo com.planner.app > "$out/rendering.txt"
adb shell input keyevent KEYCODE_HOME
sleep 15
adb shell dumpsys meminfo com.planner.app > "$out/background-memory.txt"
adb shell dumpsys batterystats com.planner.app > "$out/battery-observation.txt" || true
adb shell am force-stop com.planner.app
adb shell am start -W -n com.planner.app/.MainActivity | tee "$out/relaunch-time.txt"
wait_for_home
adb exec-out screencap -p > "$out/relaunch.png"
adb uninstall com.planner.app
adb install "$native_apks/target.apk"
adb install "$native_apks/test.apk"
adb shell am instrument -w -r com.planner.app.test/androidx.test.runner.AndroidJUnitRunner | tee "$out/native-tests.txt"
# Match the exact current source suite, not an obsolete count or a partial
# green run. Instrumentation can return host exit zero after device-side errors.
source_root=$(cd "$(dirname "$0")/.." && pwd)
expected=$(grep -RhE '^[[:space:]]*@Test([[:space:]]|$)' "$source_root/android/app/src/androidTest/kotlin" | wc -l)
[[ "$expected" -ge 34 ]]
grep -Eq "^OK \(${expected} tests?\)[[:space:]]*$" "$out/native-tests.txt"
if grep -Eq 'FAILURES!!!|INSTRUMENTATION_FAILED|INSTRUMENTATION_ABORTED|shortMsg=' "$out/native-tests.txt"; then
  echo 'Native instrumentation did not complete successfully' >&2
  exit 1
fi
