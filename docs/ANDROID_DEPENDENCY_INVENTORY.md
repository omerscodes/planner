# Android dependency inventory

Exact evidence from [license inventory run 51856200614](https://github.com/omerscodes/planner/actions/runs/51856200614).
The [machine-readable inventory](ANDROID_DEPENDENCY_INVENTORY.json) includes POM metadata, resolved binary and available source-JAR SHA-256 hashes, license-document hashes, and SDK revision. The [full supplemental text](../assets/licenses/android_third_party.json) is packaged and shown in-app. The automatic Flutter engine notice collection is an upstream conservative notice set, not a per-ABI engine SBOM.

## Locked Pub and Flutter SDK (51 entries)

| Package | Version | Scope | License | Latest reported |
|---|---|---|---|---|
| async | 2.13.1 | development/test-only | BSD-3-Clause | 2.13.1 |
| boolean_selector | 2.1.2 | development/test-only | BSD-3-Clause | 2.1.2 |
| characters | 1.4.1 | runtime-graph | BSD-3-Clause | 1.4.1 |
| clock | 1.1.3 | development/test-only | Apache-2.0 | 1.1.3 |
| code_assets | 2.2.0 | development/test-only | BSD-3-Clause | 2.2.0 |
| collection | 1.19.1 | runtime-graph | BSD-3-Clause | 1.19.1 |
| crypto | 3.0.8 | runtime-graph | BSD-3-Clause | 3.0.8 |
| fake_async | 1.3.3 | development/test-only | Apache-2.0 | 1.3.3 |
| ffi | 2.2.0 | development/test-only | BSD-3-Clause | 2.2.0 |
| file | 7.0.1 | development/test-only | BSD-3-Clause | 7.0.1 |
| flutter | 0.0.0 | runtime-graph | BSD-3-Clause | 0.0.0 |
| flutter_lints | 4.0.0 | development/test-only | BSD-3-Clause | 6.0.0 |
| flutter_test | 0.0.0 | development/test-only | BSD-3-Clause (Flutter SDK; same SDK license) | 0.0.0 |
| glob | 2.2.0 | development/test-only | BSD-3-Clause | 2.2.0 |
| hooks | 2.2.0 | development/test-only | BSD-3-Clause | 2.2.0 |
| leak_tracker | 11.0.2 | development/test-only | BSD-3-Clause | 11.0.2 |
| leak_tracker_flutter_testing | 3.0.10 | development/test-only | BSD-3-Clause | 3.0.10 |
| leak_tracker_testing | 3.0.2 | development/test-only | BSD-3-Clause | 3.0.2 |
| lints | 4.0.0 | development/test-only | BSD-3-Clause | 6.1.0 |
| listen | 1.0.1 | runtime-graph | BSD-3-Clause | 1.0.1 |
| logging | 1.3.0 | development/test-only | BSD-3-Clause | 1.3.0 |
| matcher | 0.12.20 | development/test-only | BSD-3-Clause | 0.12.20 |
| material_color_utilities | 0.13.0 | runtime-graph | Apache-2.0 | 0.13.1 |
| meta | 1.19.0 | runtime-graph | BSD-3-Clause | 1.19.0 |
| native_toolchain_c | 0.19.7 | development/test-only | BSD-3-Clause | 0.19.7 |
| path | 1.9.1 | runtime-graph | BSD-3-Clause | 1.9.1 |
| platform | 3.2.0 | runtime-graph | BSD-3-Clause | 3.2.0 |
| plugin_platform_interface | 2.1.8 | runtime-graph | BSD-3-Clause | 2.1.8 |
| process | 5.0.6 | development/test-only | BSD-3-Clause | 5.0.6 |
| pub_semver | 2.2.1 | development/test-only | BSD-3-Clause | 2.2.1 |
| record_use | 1.1.1 | development/test-only | BSD-3-Clause | 1.1.1 |
| sky_engine | 0.0.0 | runtime-graph | Flutter engine multi-license manifest | 0.0.0 |
| source_span | 1.10.2 | development/test-only | BSD-3-Clause | 1.10.2 |
| sqflite | 2.4.8 | runtime-graph | BSD-2-Clause | 2.4.8 |
| sqflite_android | 2.4.8 | runtime-graph | BSD-2-Clause | 2.4.8 |
| sqflite_common | 2.5.19 | runtime-graph | BSD-2-Clause | 2.5.19 |
| sqflite_common_ffi | 2.4.8 | development/test-only | BSD-2-Clause | 2.4.8 |
| sqflite_darwin | 2.4.6 | other-platform-runtime | BSD-2-Clause | 2.4.6 |
| sqflite_platform_interface | 2.4.4+1 | runtime-graph | BSD-2-Clause | 2.4.4+1 |
| sqlite3 | 3.9.4 | development/test-only | MIT | 3.9.4 |
| stack_trace | 1.12.2 | development/test-only | BSD-3-Clause | 1.12.2 |
| stream_channel | 2.1.4 | development/test-only | BSD-3-Clause | 2.1.4 |
| string_scanner | 1.4.1 | development/test-only | BSD-3-Clause | 1.4.1 |
| synchronized | 3.6.1+3 | runtime-graph | MIT | 3.6.1+3 |
| term_glyph | 1.2.2 | development/test-only | BSD-3-Clause | 1.2.2 |
| test_api | 0.7.14 | development/test-only | BSD-3-Clause | 0.7.16 |
| typed_data | 1.4.0 | development/test-only | BSD-3-Clause | 1.4.0 |
| vector_math | 2.4.4 | runtime-graph | BSD-3-Clause | 2.4.4 |
| vm_service | 15.4.0 | development/test-only | BSD-3-Clause | 15.4.0 |
| web | 1.1.2 | development/test-only | BSD-3-Clause | 1.1.2 |
| yaml | 3.1.4 | development/test-only | MIT | 3.1.4 |

## Selected Android release Maven modules (49 entries)

| Coordinate | Version | License/notice | Artifact scope |
|---|---|---|---|
| androidx.activity:activity | 1.8.1 | Apache-2.0 / supplement | release artifact |
| androidx.annotation:annotation | 1.8.1 | Apache-2.0 / supplement | metadata/constraint; no resolved binary |
| androidx.annotation:annotation-experimental | 1.4.0 | Apache-2.0 / supplement | release artifact |
| androidx.annotation:annotation-jvm | 1.8.1 | Apache-2.0 / supplement | release artifact |
| androidx.arch.core:core-common | 2.2.0 | Apache-2.0 / supplement | release artifact |
| androidx.arch.core:core-runtime | 2.2.0 | Apache-2.0 / supplement | release artifact |
| androidx.collection:collection | 1.1.0 | Apache-2.0 / supplement | release artifact |
| androidx.concurrent:concurrent-futures | 1.1.0 | Apache-2.0 / supplement | release artifact |
| androidx.core:core | 1.13.1 | Apache-2.0 / supplement | release artifact |
| androidx.core:core-ktx | 1.13.1 | Apache-2.0 / supplement | release artifact |
| androidx.customview:customview | 1.0.0 | Apache-2.0 / supplement | release artifact |
| androidx.exifinterface:exifinterface | 1.4.1 | Apache-2.0 / supplement | release artifact |
| androidx.fragment:fragment | 1.7.1 | Apache-2.0 / supplement | release artifact |
| androidx.interpolator:interpolator | 1.0.0 | Apache-2.0 / supplement | release artifact |
| androidx.lifecycle:lifecycle-common | 2.7.0 | Apache-2.0 / supplement | release artifact |
| androidx.lifecycle:lifecycle-common-java8 | 2.7.0 | Apache-2.0 / supplement | release artifact |
| androidx.lifecycle:lifecycle-livedata | 2.7.0 | Apache-2.0 / supplement | release artifact |
| androidx.lifecycle:lifecycle-livedata-core | 2.7.0 | Apache-2.0 / supplement | release artifact |
| androidx.lifecycle:lifecycle-livedata-core-ktx | 2.7.0 | Apache-2.0 / supplement | release artifact |
| androidx.lifecycle:lifecycle-process | 2.7.0 | Apache-2.0 / supplement | release artifact |
| androidx.lifecycle:lifecycle-runtime | 2.7.0 | Apache-2.0 / supplement | release artifact |
| androidx.lifecycle:lifecycle-viewmodel | 2.7.0 | Apache-2.0 / supplement | release artifact |
| androidx.lifecycle:lifecycle-viewmodel-savedstate | 2.7.0 | Apache-2.0 / supplement | release artifact |
| androidx.loader:loader | 1.0.0 | Apache-2.0 / supplement | release artifact |
| androidx.profileinstaller:profileinstaller | 1.3.1 | Apache-2.0 / supplement | release artifact |
| androidx.savedstate:savedstate | 1.2.1 | Apache-2.0 / supplement | release artifact |
| androidx.startup:startup-runtime | 1.1.1 | Apache-2.0 / supplement | release artifact |
| androidx.tracing:tracing | 1.2.0 | Apache-2.0 / supplement | release artifact |
| androidx.versionedparcelable:versionedparcelable | 1.1.1 | Apache-2.0 / supplement | release artifact |
| androidx.viewpager:viewpager | 1.0.0 | Apache-2.0 / supplement | release artifact |
| androidx.window.extensions.core:core | 1.0.0 | Apache-2.0 / supplement | release artifact |
| androidx.window:window | 1.2.0 | Apache-2.0 / supplement | release artifact |
| androidx.window:window-java | 1.2.0 | Apache-2.0 / supplement | release artifact |
| com.getkeepsafe.relinker:relinker | 1.4.5 | Apache-2.0 / supplement | release artifact |
| com.google.guava:listenablefuture | 1.0 | Apache-2.0 / supplement | release artifact |
| io.flutter:arm64_v8a_release | 1.0.0-9cd60c2018612c4602571f959abc20236181c996 | Flutter engine multi-license manifest / flutter-engine | release artifact |
| io.flutter:armeabi_v7a_release | 1.0.0-9cd60c2018612c4602571f959abc20236181c996 | Flutter engine multi-license manifest / flutter-engine | release artifact |
| io.flutter:flutter_embedding_release | 1.0.0-9cd60c2018612c4602571f959abc20236181c996 | Flutter engine multi-license manifest / flutter-engine | release artifact |
| io.flutter:x86_64_release | 1.0.0-9cd60c2018612c4602571f959abc20236181c996 | Flutter engine multi-license manifest / flutter-engine | release artifact |
| org.jetbrains.kotlin:kotlin-stdlib | 2.4.20 | Apache-2.0 / supplement | release artifact |
| org.jetbrains.kotlin:kotlin-stdlib-common | 2.4.20 | Apache-2.0 / supplement | metadata/constraint; no resolved binary |
| org.jetbrains.kotlin:kotlin-stdlib-jdk7 | 1.8.20 | Apache-2.0 / supplement | release artifact |
| org.jetbrains.kotlin:kotlin-stdlib-jdk8 | 1.8.20 | Apache-2.0 / supplement | release artifact |
| org.jetbrains.kotlinx:kotlinx-coroutines-android | 1.7.1 | Apache-2.0 / supplement | release artifact |
| org.jetbrains.kotlinx:kotlinx-coroutines-bom | 1.7.1 | Apache-2.0 / supplement | metadata/constraint; no resolved binary |
| org.jetbrains.kotlinx:kotlinx-coroutines-core | 1.7.1 | Apache-2.0 / supplement | metadata/constraint; no resolved binary |
| org.jetbrains.kotlinx:kotlinx-coroutines-core-jvm | 1.7.1 | Apache-2.0 / supplement | release artifact |
| org.jetbrains:annotations | 23.0.0 | Apache-2.0 / supplement | release artifact |
| org.jspecify:jspecify | 1.0.0 | Apache-2.0 / supplement | release artifact |

## Build-time tooling (not redistributed as libraries in the Android APK)

| Tool | Version | Project license |
|---|---|---|
| Flutter SDK/tool | 3.50.4 | BSD-3-Clause + engine third-party notices |
| Dart SDK | 3.14.4 | BSD-3-Clause + SDK third-party notices |
| Android Gradle Plugin | 9.3.1 | Apache-2.0 (AOSP tools) |
| Kotlin Gradle plugin | 2.4.20 | Apache-2.0 |
| Gradle distribution | 9.5.0 | Apache-2.0 + tool-distribution notices |
| Java toolchain | Temurin JDK 17 | GPL-2.0 with Classpath Exception + JDK component notices; not embedded |
| Android SDK/platform/build tools | installed CI platform SDK 36+ and Android build tools | Android SDK terms + component licenses; OS SDK/tooling not app libraries |
| bundletool | 1.18.3 | Apache-2.0; pinned SHA-256 |
| Gitleaks | 8.30.1 | source audit tool, not shipped |

The full Gradle/plugin/JDK build-tool transitive classpath is separate from the app release-runtime graph; the runtime module inventory and the package-level OSV scan must not be described as auditing every build-tool internal component.

## Upstream Flutter automatic notice groups

abseil-cpp, accessibility, ai, angle, async, benchmark, boolean_selector, boringssl, brotli, ceval, characters, clock, code_assets, collection, cpu_features, crypto, dart, dawn, devtools, double-conversion, equatable, etc1, etc_decoder, expat, fake_async, ffi, ffx_spd, fiat, file, flatbuffers, flutter, flutter_lints, freetype2, fuchsia_sdk, glfw, glob, glslang, gtest-parallel, harfbuzz, hooks, icu, include, inja, io, json, khronos, leak_tracker, leak_tracker_flutter_testing, leak_tracker_testing, libXNVCtrl, libcxx, libcxxabi, libjpeg-turbo, libjxl, libpng, libtess2, libwebp, lints, listen, llvm_libc, logging, lunarg-vulkantools, matcher, material_color_utilities, meta, native_toolchain_c, node_preamble, path, perfetto, platform, plugin_platform_interface, process, process_runner, pub_semver, rapidjson, re2, record_use, shaderc, skia, source_span, spirv-cross, spirv-tools, spring_animation, sqflite, sqflite_android, sqflite_common, sqflite_common_ffi, sqflite_darwin, sqflite_platform_interface, sqlite, sqlite3, stack_trace, stream_channel, string_scanner, swiftshader, synchronized, term_glyph, test_api, test_shaders, tonic, typed_data, vector_math, vm_service, volk, vulkan, vulkan-deps, vulkan-headers, vulkan-tools, vulkan-utility-libraries, vulkan-validation-layers, vulkan_memory_allocator, web, web_locale_keymap, web_test_fonts, wuffs, wycheproof_testvectors, xxhash, yaml, yapf, yapf_diff, zlib

Some entries apply to test or other-platform code or SDK build resources rather than a specific shipped ABI; the full original notice collection is retained. The SDK supplies the versioned engine binary and notice manifest; its internal libraries do not all have independently versioned Maven coordinates.

## Repository version evidence (2026-12-26)

Final [release/security workflow](https://github.com/omerscodes/planner/actions/runs/51917673475): all 45 non-engine Maven coordinates are published in their respective repositories. Four engine/embedding coordinates are pinned to the reviewed Flutter engine. 40 repository `release` tags differ from the resolved version; these tags may point to alpha/beta/RC builds or special empty compatibility artifacts. They are not upgrade recommendations and are not a stable-only version check. There is no universal Maven deprecation flag. Core, Loader and ViewPager were reviewed against AndroidX documentation; Loader and ViewPager are maintenance-mode transitives required by the embedding graph. No known vulnerability was returned by the locked-graph OSV query.

| Maven module | Resolved | Repository release tag | Published |
|---|---|---|---|
| androidx.activity:activity | 1.8.1 | 1.14.0-alpha03 | Yes |
| androidx.annotation:annotation | 1.8.1 | 1.11.0 | Yes |
| androidx.annotation:annotation-experimental | 1.4.0 | 1.6.0 | Yes |
| androidx.annotation:annotation-jvm | 1.8.1 | 1.11.0 | Yes |
| androidx.arch.core:core-common | 2.2.0 | 2.2.0 | Yes |
| androidx.arch.core:core-runtime | 2.2.0 | 2.2.0 | Yes |
| androidx.collection:collection | 1.1.0 | 1.7.0 | Yes |
| androidx.concurrent:concurrent-futures | 1.1.0 | 1.4.0-beta01 | Yes |
| androidx.core:core | 1.13.1 | 1.20.0 | Yes |
| androidx.core:core-ktx | 1.13.1 | 1.20.0 | Yes |
| androidx.customview:customview | 1.0.0 | 1.2.0 | Yes |
| androidx.exifinterface:exifinterface | 1.4.1 | 1.5.0-beta03 | Yes |
| androidx.fragment:fragment | 1.7.1 | 1.9.2 | Yes |
| androidx.interpolator:interpolator | 1.0.0 | 1.0.0 | Yes |
| androidx.lifecycle:lifecycle-common | 2.7.0 | 2.12.0-rc01 | Yes |
| androidx.lifecycle:lifecycle-common-java8 | 2.7.0 | 2.12.0-rc01 | Yes |
| androidx.lifecycle:lifecycle-livedata | 2.7.0 | 2.12.0-rc01 | Yes |
| androidx.lifecycle:lifecycle-livedata-core | 2.7.0 | 2.12.0-rc01 | Yes |
| androidx.lifecycle:lifecycle-livedata-core-ktx | 2.7.0 | 2.12.0-rc01 | Yes |
| androidx.lifecycle:lifecycle-process | 2.7.0 | 2.12.0-rc01 | Yes |
| androidx.lifecycle:lifecycle-runtime | 2.7.0 | 2.12.0-rc01 | Yes |
| androidx.lifecycle:lifecycle-viewmodel | 2.7.0 | 2.12.0-rc01 | Yes |
| androidx.lifecycle:lifecycle-viewmodel-savedstate | 2.7.0 | 2.12.0-rc01 | Yes |
| androidx.loader:loader | 1.0.0 | 1.2.0 | Yes |
| androidx.profileinstaller:profileinstaller | 1.3.1 | 1.4.1 | Yes |
| androidx.savedstate:savedstate | 1.2.1 | 1.6.0-rc01 | Yes |
| androidx.startup:startup-runtime | 1.1.1 | 1.2.0 | Yes |
| androidx.tracing:tracing | 1.2.0 | 2.1.0-alpha02 | Yes |
| androidx.versionedparcelable:versionedparcelable | 1.1.1 | 1.2.1 | Yes |
| androidx.viewpager:viewpager | 1.0.0 | 1.1.0 | Yes |
| androidx.window.extensions.core:core | 1.0.0 | 1.0.0 | Yes |
| androidx.window:window | 1.2.0 | 1.6.0-alpha06 | Yes |
| androidx.window:window-java | 1.2.0 | 1.6.0-alpha06 | Yes |
| com.getkeepsafe.relinker:relinker | 1.4.5 | 1.4.5 | Yes |
| com.google.guava:listenablefuture | 1.0 | 9999.0-empty-to-avoid-conflict-with-guava | Yes |
| io.flutter:arm64_v8a_release | 1.0.0-9cd60c2018612c4602571f959abc20236181c996 | SDK-pinned | SDK evidence |
| io.flutter:armeabi_v7a_release | 1.0.0-9cd60c2018612c4602571f959abc20236181c996 | SDK-pinned | SDK evidence |
| io.flutter:flutter_embedding_release | 1.0.0-9cd60c2018612c4602571f959abc20236181c996 | SDK-pinned | SDK evidence |
| io.flutter:x86_64_release | 1.0.0-9cd60c2018612c4602571f959abc20236181c996 | SDK-pinned | SDK evidence |
| org.jetbrains.kotlin:kotlin-stdlib | 2.4.20 | 2.5.20-Beta1 | Yes |
| org.jetbrains.kotlin:kotlin-stdlib-common | 2.4.20 | 2.5.20-Beta1 | Yes |
| org.jetbrains.kotlin:kotlin-stdlib-jdk7 | 1.8.20 | 2.5.20-Beta1 | Yes |
| org.jetbrains.kotlin:kotlin-stdlib-jdk8 | 1.8.20 | 2.5.20-Beta1 | Yes |
| org.jetbrains.kotlinx:kotlinx-coroutines-android | 1.7.1 | 1.12.0-rc01 | Yes |
| org.jetbrains.kotlinx:kotlinx-coroutines-bom | 1.7.1 | 1.12.0-rc01 | Yes |
| org.jetbrains.kotlinx:kotlinx-coroutines-core | 1.7.1 | 1.12.0-rc01 | Yes |
| org.jetbrains.kotlinx:kotlinx-coroutines-core-jvm | 1.7.1 | 1.12.0-rc01 | Yes |
| org.jetbrains:annotations | 23.0.0 | 26.1.0 | Yes |
| org.jspecify:jspecify | 1.0.0 | 1.0.1 | Yes |

### ListenableFuture inherited license evidence

- [Exact parent POM](https://repo.maven.apache.org/maven2/com/google/guava/guava-parent/26.0-android/guava-parent-26.0-android.pom) SHA-256 `f8698ab46ca996ce889c1afc8ca4f25eb8ac6b034dc898d4583742360016cc04`; Apache License 2.0.
- [Exact source archive](https://repo.maven.apache.org/maven2/com/google/guava/listenablefuture/1.0/listenablefuture-1.0-sources.jar) SHA-256 `3d1bd8d4a39b293612a40e547ec51d9ce34fa638d7adeae83871cdbe2923b161`; Copyright (C) 2007 The Guava Authors.
- The repository `9999.0-empty-to-avoid-conflict-with-guava` is an empty conflict-avoidance artifact, not a normal security upgrade from 1.0.
