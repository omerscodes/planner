#!/usr/bin/env bash
# Disposable CI emulators ONLY. Never use on a phone with user data.
set -euo pipefail
api="$1" page="$2" release="$3" debug="$4" native="$5" out="$6"
mkdir -p "$out/release" "$out/debug-native"
adb shell getprop > "$out/device-properties.txt"
adb shell cat /proc/meminfo > "$out/device-memory.txt"
actual_api=$(adb shell getprop ro.build.version.sdk | tr -d '\r')
actual_page=$(python3 -c 'import sys; sys.path.insert(0, "tool"); from android_release_runtime import read_page_size; print(read_page_size())')
[[ "$actual_api" == "$api" && "$actual_page" == "$page" ]]
sha256sum "$release" "$debug" "$native/target.apk" "$native/test.apk" > "$out/apk-sha256.txt"
# Keep evidence and independently run both suites when one fails. The release
# and debug binaries have different signing keys; a fresh install is mandatory.
release_rc=0
native_rc=0
python3 tool/android_release_runtime.py "$out/release" "$release" "$page" --api "$api" || release_rc=$?
adb shell am force-stop com.planner.app || true
adb uninstall com.planner.app || true
if adb shell pm list packages com.planner.app | tr -d '\r' | grep -Fxq 'package:com.planner.app'; then
  echo 'Release package could not be removed; refusing a mixed-signature test' >&2
  native_rc=1
else
  bash tool/android_compat_test.sh "$debug" "$native" "$out/debug-native" || native_rc=$?
fi
# Prevent an empty or partial instrumentation suite from being counted as green.
if ! grep -Eq '^OK \(19 tests\)[[:space:]]*$' "$out/debug-native/native-tests.txt"; then
  native_rc=1
fi
printf '{"api":%s,"pageSize":%s,"releaseExit":%s,"debugNativeExit":%s}\n' "$api" "$page" "$release_rc" "$native_rc" > "$out/summary.json"
cat "$out/summary.json"
[[ "$release_rc" == 0 && "$native_rc" == 0 ]]
