# Third-party notices — Planner Android

Planner includes open-source components that retain their respective rights and
licenses. The proprietary [Planner license](LICENSE) does not restrict rights
granted by the separate third-party licenses.

**Offline access to full notices:** Settings → About and licenses. Flutter
collects the original Flutter framework, Dart/engine and Pub license texts into
its bundled notice archive, and Planner registers the additional
[Android Maven and icon license texts](assets/licenses/android_third_party.json)
in the same screen. No Internet connection is required.

## Exact dependency inventory

- [Human-readable package/version/license inventory](docs/ANDROID_DEPENDENCY_INVENTORY.md)
- [Machine-readable inventory and upstream artifact evidence](docs/ANDROID_DEPENDENCY_INVENTORY.json)
- [Full dependency, licensing and IP audit](docs/ANDROID_DEPENDENCY_IP_AUDIT.md)

The Android runtime graph contains these direct and transitive families:

| Component | License evidence |
|---|---|
| Flutter framework and SDK (including embedded Dart runtime) | BSD-3-Clause for Flutter framework; SDK-provided full engine notice manifest contains separate license terms for its included components. |
| Dart packages (characters, collection, crypto, meta, path, platform, vector_math and others) | Resolved package LICENSE files; generally BSD-3-Clause. Exact license per package is in the inventory. |
| Material color utilities | Apache-2.0. |
| Sqflite plugin family | BSD-2-Clause; Copyright (c) 2019, Alexandre Roux Tekartik. Includes Android implementation and shared database APIs. |
| Synchronized | MIT; Copyright (c) 2016, Alexandre Roux Tekartik. |
| AndroidX, Kotlin, Kotlin coroutines, JetBrains annotations, ReLinker, JSpecify | Apache-2.0 per exact Maven POMs. |
| Guava ListenableFuture 1.0 | Apache-2.0; inherits Guava parent license. Copyright (C) 2007 The Guava Authors. |
| Material Icons font (Google LLC) | Apache-2.0. Embedded font notice: Copyright 2019 Google LLC. All Rights Reserved. Flutter subsets the font for release. |
| Material Design star vector (Google) | Apache-2.0; adapted fill color and path representation in Planner. |

Apache-2.0 redistribution terms and all identified separate license texts
are retained; see the full asset and the original upstream notice collection.
The exact bundled Flutter notice archive includes additional permissive and
multi-license SDK entries, including ICU/Unicode terms and Apache-2.0 with LLVM
exceptions. Its complete text is retained rather than replaced by this table.
The Android system provides its SQLite implementation and platform UI/fonts;
these system components are not separately packaged by Planner. SQLite's
core source code is dedicated to the public domain; see [upstream](https://www.sqlite.org/copyright.html).
Dev-only SQLite FFI package includes its own MIT/BSD terms, listed in the
inventory. Development/test tools and other-platform plugins are shown
separately; a notice in the conservative Flutter collection is not proof
that code from every package is included in the Android binary.

## Artwork and other-platform material

Planner's checkmark icon and geometric UI paths were created for this project
according to project history; the identity and rights of the actual copyright
holder, source/design ownership, and title/logo trademark clearance require
owner confirmation. The known Material artwork is separately attributed above.
The store pack uses emulator captures and original layout artwork; verify the
provenance of promotional typography and incidental system imagery before
publication. The Android release ships no separate stock photos, audio,
video, or text-font files. The Material icon font is explicitly bundled.

Apple frameworks and system SF Symbols concern the separate iOS design, not
the Android release; confirm their terms before an iOS release.

## Sources

- [Flutter licensing FAQ](https://docs.flutter.dev/resources/faq)
- [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0)
- [Material Icons upstream license](https://github.com/google/material-design-icons/blob/master/LICENSE)
- [Guava upstream project license](https://github.com/google/guava/blob/master/LICENSE)
- [Google Play intellectual property policy](https://support.google.com/googleplay/android-developer/answer/9888072)

Re-review licenses and security advisories whenever the lockfile, resolved
Maven graph, SDK/engine or artwork changes. The release gate requires an
updated reviewed inventory, including matching packaged notice bytes. This
document is a technical attribution record, not legal clearance.
