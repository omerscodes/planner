#!/usr/bin/env bash
# Generate and audit an explicitly signed Android App Bundle. No Play upload.
set -euo pipefail
export LC_ALL=C
mode="${1:?qa or upload}"
app="$(realpath "${2:?generated Flutter project}")"
mkdir -p "${3:?output directory}"
out="$(realpath "$3")"
root="$(cd "$(dirname "$0")/.." && pwd)"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
umask 077

normalize_fingerprint() { tr -d ':[:space:]' | tr '[:lower:]' '[:upper:]'; }
if [[ "$mode" == qa ]]; then
  # Disposable test signing. Never use this key for Play or future users.
  export PLANNER_SIGNING_KEYSTORE="$temp/qa.p12"
  export PLANNER_SIGNING_STORE_PASSWORD="$(openssl rand -hex 24)"
  export PLANNER_SIGNING_KEY_PASSWORD="$PLANNER_SIGNING_STORE_PASSWORD"
  export PLANNER_SIGNING_KEY_ALIAS="planner-qa"
  keytool -genkeypair -keystore "$PLANNER_SIGNING_KEYSTORE" -storetype PKCS12 \
    -storepass:env PLANNER_SIGNING_STORE_PASSWORD -keypass:env PLANNER_SIGNING_KEY_PASSWORD \
    -alias "$PLANNER_SIGNING_KEY_ALIAS" -keyalg RSA -keysize 2048 -validity 30 -dname 'CN=Planner QA ONLY'
  filename="Planner-QA-DO-NOT-UPLOAD"
elif [[ "$mode" == upload ]]; then
  python3 "$root/store/google-play/play_publication_preflight.py"
  echo "BLOCKED: direct upload signing disabled. Use the protected same-run Play promotion workflow." >&2
  exit 1
else
  echo "Unknown mode: $mode"; exit 1
fi
: "${PLANNER_SIGNING_KEYSTORE:?}" "${PLANNER_SIGNING_STORE_PASSWORD:?}" \
  "${PLANNER_SIGNING_KEY_ALIAS:?}" "${PLANNER_SIGNING_KEY_PASSWORD:?}"
test -s "$PLANNER_SIGNING_KEYSTORE"
cert="$(keytool -exportcert -keystore "$PLANNER_SIGNING_KEYSTORE" -alias "$PLANNER_SIGNING_KEY_ALIAS" \
  -storepass:env PLANNER_SIGNING_STORE_PASSWORD | sha256sum | cut -d' ' -f1 | normalize_fingerprint)"
cd "$app"
test -s "$root/pubspec.lock"
cmp pubspec.lock "$root/pubspec.lock"
cmp pubspec.yaml "$root/pubspec.yaml"
test ! -e "$out/$filename.aab" && test ! -e "$out/$filename.apk" || { echo "Refusing stale QA output directory"; exit 1; }
version="$(sed -n 's/^version: *\([^+]*\)+[0-9]*$/\1/p' pubspec.yaml)"
code="$(sed -n 's/^version: *[^+]*+\([0-9]*\)$/\1/p' pubspec.yaml)"
test -n "$version"; test -n "$code"
[[ "$code" =~ ^[0-9]+$ && "${#code}" -le 10 ]] && (( 10#$code >= 1 && 10#$code <= 2100000000 )) || { echo "Invalid versionCode"; exit 1; }

flutter --version --machine > "$out/flutter-version.json"
# Resolve the exact graph before building; the notice manifest is tied to the
# checked-in Pub lock and SDK revision. Unknown dependencies require review.
(cd android && PLANNER_MAVEN_INVENTORY="$out/maven-runtime.json" \
    ./gradlew -I "$root/tool/security_dependencies.gradle" :app:plannerSecurityInventory)
python3 "$root/tool/license_gate.py" "$root" pubspec.lock \
  "$out/maven-runtime.json" "$out/flutter-version.json"
bash "$root/tool/android_build_retry.sh" appbundle --release --no-pub --target-platform android-arm,android-arm64,android-x64
aab="$app/build/app/outputs/bundle/release/app-release.aab"
test -s "$aab"
cmp pubspec.lock "$root/pubspec.lock"
# Ensure the dependency graph did not drift during the actual build.
(cd android && PLANNER_MAVEN_INVENTORY="$temp/maven-after-build.json" \
    ./gradlew -I "$root/tool/security_dependencies.gradle" :app:plannerSecurityInventory)
cmp "$out/maven-runtime.json" "$temp/maven-after-build.json"

jarsigner -verify "$aab" > "$out/jarsigner.txt"
grep -q 'jar verified' "$out/jarsigner.txt"
java "$root/tool/BundleSigner.java" verify "$aab" "$cert" qa
actual="$(keytool -printcert -jarfile "$aab" | awk '/SHA256:/{print $2; exit}' | normalize_fingerprint)"
[[ "$actual" == "$cert" ]] || { echo "Unexpected bundle signer."; exit 1; }
printf '%s\n' "$cert" > "$out/signing-cert-sha256.txt"
# Pin the official upstream bundletool release asset and verify its published SHA-256 before executing it.
bundletool="$temp/bundletool.jar"
curl --fail --location --retry 4 --retry-all-errors --connect-timeout 30 \
  https://github.com/google/bundletool/releases/download/1.18.3/bundletool-all-1.18.3.jar -o "$bundletool"
printf '%s  %s\n' 'a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29' "$bundletool" | sha256sum -c -
printf '%s\n' 'a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29' > "$out/bundletool-sha256.txt"
java -jar "$bundletool" validate --bundle="$aab"
java -jar "$bundletool" dump manifest --bundle="$aab" --module=base > "$out/manifest.xml"
java -jar "$bundletool" dump config --bundle="$aab" > "$out/bundle-config.txt"
java --class-path "$bundletool" "$root/tool/BackupRuleAudit.java" "$aab" > "$out/compiled-backup-rules.txt"
cat "$out/compiled-backup-rules.txt"
python3 "$root/tool/android_release_audit.py" "$aab" "$out/manifest.xml" "$out/bundle-config.txt" "$version" "$code" "$out/audit.json"
if [[ "$mode" == qa ]]; then
  # Exercise the actual bundle-produced, release-mode installable APK.
  printf '%s' "$PLANNER_SIGNING_STORE_PASSWORD" > "$temp/password"
  java -jar "$bundletool" build-apks --bundle="$aab" --output="$temp/app.apks" --mode=universal \
    --ks="$PLANNER_SIGNING_KEYSTORE" --ks-key-alias="$PLANNER_SIGNING_KEY_ALIAS" \
    --ks-pass="file:$temp/password" --key-pass="file:$temp/password"
  unzip -p "$temp/app.apks" universal.apk > "$temp/universal.apk"
  buildtools="$(find "${ANDROID_HOME:?}/build-tools" -name zipalign -type f | sort -V | tail -1 | xargs dirname)"
  "$buildtools/apksigner" verify --print-certs "$temp/universal.apk" > "$out/apksigner.txt"
  "$buildtools/zipalign" -c -P 16 -v 4 "$temp/universal.apk" > "$out/zipalign.txt"
  cp "$temp/universal.apk" "$out/$filename.apk"
  # Measure split delivery too; the universal APK includes all architectures.
  java -jar "$bundletool" build-apks --bundle="$aab" --output="$temp/split.apks" \
    --ks="$PLANNER_SIGNING_KEYSTORE" --ks-key-alias="$PLANNER_SIGNING_KEY_ALIAS" \
    --ks-pass="file:$temp/password" --key-pass="file:$temp/password"
  python3 "$root/tool/android_size_report.py" "$aab" "$out/$filename.apk" \
    "$temp/split.apks" "$bundletool" "$out/size-report.json"
fi
cp "$aab" "$out/$filename.aab"
license_args=(--archive "$out/$filename.aab")
if [[ "$mode" == qa ]]; then license_args+=(--archive "$out/$filename.apk"); fi
python3 "$root/tool/license_gate.py" "$root" pubspec.lock \
  "$out/maven-runtime.json" "$out/flutter-version.json" "${license_args[@]}" \
  --report "$out/license-audit.json"
cp pubspec.lock "$out/pubspec.lock"
flutter pub deps --style=compact > "$out/dependencies.txt"
(cd "$out"; sha256sum "$filename".* > SHA256SUMS)
