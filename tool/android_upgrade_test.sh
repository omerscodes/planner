#!/usr/bin/env bash
# Disposable CI emulator only; never run against a user's phone.
set -euo pipefail
old="$1"
new="$2"
out="$3"
mkdir -p "$out"
temp=$(mktemp -d)
trap 'rm -rf "$temp"; adb logcat -d -t 2000 >"$out/logcat.txt" || true' EXIT
signer=$(find "$ANDROID_HOME/build-tools" -path '*/apksigner' -type f | sort -V | tail -1)
test -n "$signer"
aapt="$(dirname "$signer")/aapt"
old_version=$("$aapt" dump badging "$old" | sed -n "s/^package:.*versionCode='\([^']*\)'.*/\1/p")
new_version=$("$aapt" dump badging "$new" | sed -n "s/^package:.*versionCode='\([^']*\)'.*/\1/p")
echo "Baseline versionCode=$old_version candidate=$new_version" | tee "$out/versions.txt"
test "$new_version" -ge "$old_version"
keytool -genkeypair -keystore "$temp/test.jks" -storepass disposable-ci -keypass disposable-ci   -alias disposable -keyalg RSA -keysize 2048 -validity 30 -dname 'CN=Disposable Planner CI'
for version in old new; do
  if [ "$version" = old ]; then file="$old"; else file="$new"; fi
  "$signer" sign --ks "$temp/test.jks" --ks-key-alias disposable --ks-pass pass:disposable-ci     --key-pass pass:disposable-ci --out "$temp/$version.apk" "$file"
  "$signer" verify "$temp/$version.apk"
done
python3 tool/android_upgrade_test.py "$out" "$temp/old.apk" "$temp/new.apk"
