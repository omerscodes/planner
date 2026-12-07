# Third-party notices

Planner is built on open-source software. These components are used under their own licenses. The app also lists them automatically under Settings > About and licenses (Flutter collects the full license texts at build time).

## Shipped in the app
| Component | Use | License |
|---|---|---|
| Flutter framework and Dart SDK (Google, The Flutter Authors) | UI and runtime | BSD 3-Clause |
| `sqflite` (Copyright (c) 2019, Alexandre Roux Tekartik) | Local database | BSD 2-Clause |
| `path` (Dart project authors) | File paths | BSD 3-Clause |
| `home_widget` (Copyright (c) Anton Borries) | Sharing data with widgets | BSD 3-Clause |
| Material Icons font (Google), bundled by Flutter | Icons | Apache License 2.0 |
| AndroidX `core-ktx` and the Kotlin standard library (Google, JetBrains) | Android notifications and widgets | Apache License 2.0 |

## Used only to develop and test (not shipped)
| Component | License |
|---|---|
| `flutter_test`, `flutter_lints` | BSD 3-Clause |
| `sqflite_common_ffi` (Tekartik) | BSD 2-Clause |
| Inter typeface (Rasmus Andersson), used only to draw the preview images in `screenshots/` | SIL Open Font License 1.1 |

## Not redistributed
Apple frameworks (SwiftUI, WidgetKit, ActivityKit, App Intents, UserNotifications) and Android platform APIs are used through the operating system and are governed by Apple's and Google's developer terms.

## Original work
The app code, the app icon (a white check mark on a purple tile) and the preview images were created for this project. The reference images you supplied remain your property.

## Checks done (26 Nov 2026)
- Licenses of `sqflite`, `sqflite_common_ffi` (BSD-2-Clause) and `home_widget` (BSD-3-Clause) were read on pub.dev. The others in the tables are from general knowledge; re-check them when you change versions (`flutter pub deps` lists the full tree, and the in-app licenses page lists everything that ships).
- BSD licenses require the copyright notice and disclaimer to travel with binary copies. The in-app page (Settings > About and licenses) does that.
- The star icon (`ic_star.xml`) uses the Material Design star outline, which is Apache License 2.0.
- SF Symbols `checklist` and `checkmark` appear only inside the iPhone widget and Live Activity screens. Apple permits SF Symbols in app UI, but not in an app icon or logo; the app icon here is a custom drawing.
- No fonts, photos, audio or third-party artwork are bundled. The app uses each phone's system font.
- Store screenshots must be real captures from a device. The images in `screenshots/` are illustrations and imitate system screens, so don't upload them to a store.
