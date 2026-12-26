# Planner Android dependency, licensing and IP audit

Review date: 26 December 2026 (Israel). Baseline development commit:
`741ba3ea7dc2311fb274942a872d9be97313d5b4`. Scope: Android 1.0.0+5,
including the exact locked Pub graph, Gradle-resolved Android release runtime
graph, Flutter engine notice manifest and the packaged APK/AAB, plus the
repository's artwork and proposed Play listing. This document is an engineering
compliance review, not a legal opinion or a guarantee of clearance.

## Findings and technical changes

1. The preceding release's Flutter `NOTICES.Z` contained 1,683 license blocks
   but no identifiable AndroidX, Kotlin, ReLinker, JSpecify, or ListenableFuture
   title. The existing notice document only listed a few packages and implied
   automatic Flutter collection covered the whole app. It also incorrectly said
   no fonts were bundled. Flutter's collected notices are retained unchanged;
   a separate reviewed supplement is exposed through the **existing offline
   Settings > About and licenses** interface (no new runtime dependency).
2. The preceding AAB contained five density-specific Flutter-logo
   `ic_launcher.png` template files. They were redundant on supported Android
   versions but actually packaged. Bootstrap now removes those generated
   placeholders; the adaptive Planner checkmark and an equivalent unqualified
   Planner vector fallback are used. Existing adaptive artwork and app design
   are unchanged.
3. The existing native Material Design star attribution identified an outline
   icon; the actual vector is a filled star. Source attribution now notes the
   Material-derived vector and its adaptation. The tree-shaken Material Icons
   OTF contains the internal font notice "Copyright 2019 Google LLC. All Rights
   Reserved." and upstream Material Icons are licensed under Apache-2.0.
4. The license gate compares the Pub lock digest, exact selected Maven module
   coordinates and SDK/engine revision with reviewed evidence, validates the
   supplemental notice asset and verifies it in the actual APK and AAB along with
   Flutter's automatic notice groups and approved native libraries. It also
   rejects generated launcher PNGs in the AAB. Production release flow checks
   the inventory before handling signing secrets. The copyright holder
   placeholder blocks the protected Play-signing job until the owner supplies
   the actual identity. The proprietary license explicitly excepts third-party
   rights. No runtime networking or new dependencies are introduced.

## Asset and ownership review

**Runtime assets:** existing launcher foreground, adaptive icons, and the
notification status logo consist of the checkmark and geometric paths. The
calendar, list, sun, circle check/uncheck, chevrons and widget previews use
simple vector geometry and layouts; no other third-party asset was positively
identified. Shape similarity does not establish independent creation or
trademark clearance. The known Material star vector and Material Icons font
have explicit attribution. Other text is rendered through the platform fonts;
no separately vendored text-font file is tracked. The APK's executable
Flutter shaders are part of the SDK, not independent artwork. Previously
packaged template Flutter logo artwork is removed.

**Store graphics:** inspected the Play icon, feature graphic and all six
phone screenshots in `store/google-play`. The four full-interface captures
are from the earlier linked Android emulator runs; the widget and lock-screen
composites use real captured UI crops and a neutral layout with synthetic
seed tasks. The widget crop contains a small amount of emulator wallpaper;
the task-editor capture includes the OS keyboard, system UI and typography.
These are incidental captures, not logos intentionally used as branding or a
claim of endorsement. The precise font file used for newly typeset promotional
copy was not documented. The old notice about Inter in a missing
`screenshots/` directory does not establish the current promotional font.
Obtain provenance/permission for incidental system artwork and promotional
lettering or replace those portions with demonstrably licensed elements before
submission. No separate commercial font, photo, music, video or externally
sourced artwork was found in the tracked Android assets. The iOS AppIcon PNG
matches the Planner checkmark style; iOS and SF Symbols distribution compliance
are outside the Android release audit. See
[ASSET_VALIDATION.md](../store/google-play/ASSET_VALIDATION.md) and
[SCREENSHOTS_AND_ALT_TEXT.md](../store/google-play/SCREENSHOTS_AND_ALT_TEXT.md).

**Owner/legal gates (not established by engineering):**
- Identify the actual copyright holder and confirm rights/assignments for
  source, initial reference designs, prior contributors, and commissioned or
  AI-assisted artwork. Replace "the Planner authors" in `LICENSE` and
  `lib/legal.dart` only with the approved legal identity.
- Clear the proposed name **Planner: Tasks & Widgets**, violet-checkmark
  logo, and `com.planner.app` package identifier for intended launch markets.
  Generic appearance is not a trademark search, legal opinion or reservation.
  Confirm identity and package availability in the owner's Play Console.
- Verify rights to promotional text/typography and any screen captures of
  Android/keyboard/wallpaper elements. Retain the existing capture provenance,
  actual permissions where necessary, and final owner-approved listing.
- Confirm merchant/developer name, support email, privacy policy and target
  markets. A copyright/license check does not establish patent freedom to
  operate, trademark clearance, privacy-law compliance or Play acceptance.

## Authoritative guidance

- [Flutter licensing and license display FAQ](https://docs.flutter.dev/resources/faq)
- [Apache License 2.0, including redistribution and NOTICE conditions](https://www.apache.org/licenses/LICENSE-2.0)
- [Google Material Design Icons upstream license](https://github.com/google/material-design-icons/blob/master/LICENSE)
- [Material Icons upstream licensing guidance](https://github.com/google/material-design-icons)
- [SQLite copyright/public-domain statement](https://www.sqlite.org/copyright.html)
- [Kotlin standard library JDK 7/8 additions merged in 1.8](https://kotlinlang.org/docs/whatsnew18.html)
- [Google Play intellectual property policy](https://support.google.com/googleplay/android-developer/answer/9888072)
- [Google Play third-party SDK notices](https://support.google.com/googleplay/android-developer/answer/10358880)
- [Google Play SDK Index](https://support.google.com/googleplay/android-developer/answer/12034434)
- [AndroidX Loader release notes](https://developer.android.com/jetpack/androidx/releases/loader)
- [AndroidX ViewPager release notes](https://developer.android.com/jetpack/androidx/releases/viewpager)
- [Google Play target API requirements](https://developer.android.com/google/play/requirements/target-sdk)
- [Android 16 KB page-size support](https://developer.android.com/guide/practices/page-sizes)

Google Play can report SDK warnings based on the final uploaded artifact;
a clean local dependency report does not replace that account-specific check.

## Exact dependency evidence and decisions

The successful [dependency evidence workflow](https://github.com/omerscodes/planner/actions/runs/51856200614) collected the locked Pub graph, Pub-outdated JSON, all 49 selected Maven POMs, 45 resolved binary artifacts and 44 available sources artifacts. The machine-readable inventory records exact package coordinates, POM/artifact/legal-file SHA-256 evidence, SDK revisions and required Flutter notice groups. The first evidence attempt failed because AGP 9 exposes ambiguous project variants; the corrected collector filters external Maven modules before selecting artifacts. Sqflite's Android project source is audited through the locked Pub archive.

- **Pub/SDK:** 51 graph entries (48 hosted, three SDK). 37 BSD-3-Clause package/framework files, six BSD-2-Clause files, three Apache-2.0 files, three MIT files, Flutter SDK test licensing and the SDK engine multi-license manifest. 18 entries are reachable from declared main dependencies, including the platform-specific Darwin plugin in the federated graph; 33 are test/development-only. All direct hosted runtime dependencies are actually imported and at the latest versions reported by Pub. None of the 51 entries was marked discontinued, retracted or affected by a Pub advisory in the outdated report. The later versions of flutter_lints/lints are not a runtime/security fix; material_color_utilities/test_api versions are selected by the reviewed SDK. No arbitrary overrides or major-version updates were added.
- **Maven:** 45 modules are identified as Apache-2.0; four Flutter engine/embedding modules rely on the complete BSD framework and multiple engine notices. The exact ListenableFuture POM declares a parent rather than a license; Google upstream identifies it as Apache-2.0, and final CI verifies the parent POM and exact source archive copyright. The AndroidX ExifInterface license text present in both source and binary archives is included verbatim; the canonical full Apache-2.0 text from the resolved material_color_utilities package is shared among the other applicable module labels. No separate NOTICE file was found by the evidence collector in the resolved archives; source JARs were inspected when published. Package-coordinate metadata-only modules are included conservatively without asserting their binaries ship.
- **Redundancy:** Planner's native code uses AndroidX Core APIs, not KTX extensions. The direct Gradle declaration is changed to core at the same version; core-ktx remains necessary in the selected Flutter/AndroidX dependency graph (fragment and lifecycle dependencies). Kotlin JDK 7/8 artifacts are compatibility transitives, not separately declared in Planner; Kotlin documentation recommends not declaring them separately. Do not exclude those or the Flutter embedding's ReLinker/window/lifecycle dependencies merely because Planner does not directly import them. No new dependency added.
- **Build tooling:** Flutter 3.50.4 / Dart 3.14.4; engine revision 9cd60c2018612c4602571f959abc20236181c996; AGP 9.3.1; Kotlin Gradle plugin 2.4.20; Gradle 9.5.0; JDK 17; bundletool 1.18.3. Build-only tool terms are separate; their complete internal transitive graph is not redistributed in the AAB or covered by the runtime scanner.
- **Flutter native engine:** the baseline APK's engine/Pub collection contains 1,683 sections and 121 unique group names; the complete collection covers permissive and mixed SDK terms, including Unicode, LLVM exceptions and CC0/public-domain Ahem test-font notices. No GNU GPL/LGPL or MPL license text was identified by the manifest scan; mentions in LLVM exception text are not a GPL distribution finding. The exact binary contains only libapp.so and libflutter.so for each included ABI. The SDK notice collection is not a per-ABI SBOM: the engine's internal libraries are not independently enumerated by the Maven or Pub resolver. OS-provided SQLite, OS fonts, and Android platform libraries are not separate bundled binaries. No rights are asserted for those platform components.

The [dependency list](ANDROID_DEPENDENCY_INVENTORY.md) is the detailed per-package record. This audit covers resolved release dependencies, SDK-distributed notices, artifact structure, and inspected art. It does not prove every linked engine component is reachable, independently clear every patent/trademark, or replace a counsel-reviewed license conclusion. The final OSV scan and version metadata checks are part of release CI.


## Verified release evidence (5f119fabeaf0439fc585e1322a0093eb0188d8a9)

The [release run](https://github.com/omerscodes/planner/actions/runs/51917673475) successfully built, signed with a disposable QA key, and audited both release-mode archives. This was **not** a Play-upload bundle or production signing operation. The exact target package, version (1.0.0+5), API 26 minimum and API 36 target, expected permission list, disabled backup/cleartext, non-debuggable flag, native alignment, and bundle structure all passed release checks. Android 16 KB runtime was exercised on API 35; API 36 was exercised at 4 KB. Both passed and task completion persisted through relaunch. The automatic notices and Material Icons font are byte-identical to the previous candidate; all 121 notice group names and 1,683 sections remain, and the supplement is present with matching digest in both archives. The generated Flutter icon fallback PNGs are absent. All six packaged native library entries (libapp.so/libflutter.so on three ABIs) match the approved set.

- QA APK: 52,288,819 bytes; SHA-256 `b788907e0447f774f55d6c1805c485eda67c3dca6a2c2b2fbf89e3b88b9ff18b`.
- QA AAB: 51,690,952 bytes; SHA-256 `46c00d76341f6d07da8ad49132df0c9d828af3c4cbe60be60692be86accbeed6`.
- License supplement: SHA-256 `0915fa8573019adcac006cd6d217e3544ce822ce2351c00d32583b824f90162e`.
- Universal APK is 4,322 bytes smaller than the preceding QA candidate; bundletool estimates 8,315,705 bytes for an ARM64 API 35 delivery. These are build measurements, not installed storage size or a promise of Play download size.
- Local independent extraction/checksum/gate verification of both downloaded archives passed. Baseline AAB was correctly rejected by the new packaging gate.

### Final security and maintenance review

The same [release run, security-dependencies job](https://github.com/omerscodes/planner/actions/runs/51917673475/job/160519120187) queried OSV for all 48 locked hosted Pub packages and 49 release Maven modules: `no-known-matches` (zero known advisory matches). Source and available Git history secret scans (59 commits) passed. All 45 non-engine Maven version records were retrieved; all 45 exact selected versions were listed. The remaining four modules are pinned to Flutter's reviewed engine revision. Forty repository release tags differ from the selected version, including pre-releases and the empty ListenableFuture compatibility tag. The full version snapshot and inherited Guava license hashes are in the [human-readable inventory](ANDROID_DEPENDENCY_INVENTORY.md). AndroidX Loader and ViewPager are maintenance-mode transitives; retaining them preserves the tested Flutter/AndroidX graph. There is no universal Maven deprecated-package registry. No security-driven upgrade or removal was indicated; do not blindly upgrade selected transitive dependencies. This is a point-in-time advisory scan, not a vulnerability-free guarantee or separate binary vulnerability enumeration of Flutter's engine internals.

### Regression verification

- 26/26 Python audit tests passed locally (including seven new license-gate tests); baseline archive rejection, actual APK/AAB validation, Python compilation, shell syntax and YAML/XML checks passed.
- [Main CI](https://github.com/omerscodes/planner/actions/runs/51917673467): Flutter analyzer succeeded; 119/119 Flutter tests passed (two new tests verify offline notice content and one-time registry insertion); both timezone-specific tests passed; Android API 34 emulator job passed. Android API 30, 35 and 36 compatibility jobs passed, each with 30 native instrumentation tests.
- [Release-mode runtime matrix](https://github.com/omerscodes/planner/actions/runs/51917673475): API 35 / 16 KB and API 36 / 4 KB passed. QA upload job was intentionally skipped.
- [Google Play materials](https://github.com/omerscodes/planner/actions/runs/51917673473): 44/44 static asset and metadata checks passed.
- Main CI in-place old-to-new debug APK upgrade passed using distinct previously published and current artifacts; test preserves data across update. Swift-only job was still queued at final Android audit observation and is outside this Android audit.
- [Advanced background stress](https://github.com/omerscodes/planner/actions/runs/51917673466): the Dart database fault/concurrency test passed; API 30 / 4 KB, API 35 / 16 KB and API 36 / 4 KB native stress and emulator background/reboot jobs all passed. Each completed four native stress tests with 494 concurrent toggles, 1,000-task capacity, 48 reminder records and corruption recovery; 20 journal actions over an actual emulator reboot; deep Doze/battery-saver reminder delivery and consumption **after** idle (not during deep idle); 60 real background RemoteViews clicks across three cycles, with verified SQLite integrity and expected task state.
- [Android preview](https://github.com/omerscodes/planner/actions/runs/51917673527): ten running-app screenshots captured successfully, including home, settings, editor, completed tasks, widget, notification and lock-screen views. Capture success is not a second ownership determination or human visual/accessibility inspection of that new capture set.

All Android-scoped regression jobs above succeeded. Physical Android devices and production Play Console upload/review are outstanding. The QA signer is intentionally disposable; its self-signed/short-lived certificate warnings are expected and it must not be used for Play. A previous QA installation signed with a different disposable key cannot necessarily be upgraded with this APK; export or preserve needed tasks before uninstalling any prior QA build. These constraints do not change production update or data migration policy.
