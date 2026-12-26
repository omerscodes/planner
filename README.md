# Planner: setup guide

This folder holds the source files only (no generated Flutter scaffolding). Follow these steps in order.

## 1. Create the Flutter project and drop the files in
```bash
flutter create --org com.planner --project-name planner --platforms ios,android planner_app
cd planner_app
# copy everything from this folder over the new project (overwrite when asked):
#   lib/  test/  pubspec.yaml  analysis_options.yaml  ios/  android/
flutter pub get
flutter analyze
flutter test
```
`--org com.planner` gives Android `applicationId` `com.planner.planner`; change it to **`com.planner.app`** in `android/app/build.gradle(.kts)` (`applicationId` and `namespace`) so it matches the Kotlin package.

## 2. Android (5 minutes)
1. Delete the template's own `MainActivity.kt` (under `kotlin/com/planner/planner/`), and keep `kotlin/com/planner/app/MainActivity.kt`.
2. In `android/app/build.gradle(.kts)` dependencies add: `implementation("androidx.core:core-ktx:1.13.1")`.
3. Merge `AndroidManifest.additions.xml` into `android/app/src/main/AndroidManifest.xml`.
4. Run on a device or emulator, long-press the Home screen → Widgets → Planner.
5. Use the widget icon on Home (or Settings gear → Widget & lock screen) → turn on "Lock Screen card", then choose **Allow notifications** explicitly on Android 13+ if permission is missing. This is optional; tasks and the home widget work without it. The displayed status distinguishes requested, blocked and posted. See [Android setup help](docs/ANDROID_FIRST_USE_SETUP.md).

## 3. iOS (10 minutes, Xcode 15+)
1. Open `ios/Runner.xcworkspace`. Set the Runner **deployment target to 17.0**.
2. Runner target → Signing & Capabilities → **App Groups** → `group.com.planner.app`. (`Runner.entitlements` is included: set it as the target's Code Signing Entitlements if Xcode didn't pick it up.)
3. File → New → Target → **Widget Extension**, name `PlannerWidgets`, **untick** "Include Live Activity" and "Include Configuration App Intent". Delete the generated Swift files, then add `ios/PlannerWidgets/PlannerWidget.swift` and `PlannerLiveActivity.swift`. Set its deployment target to 17.0 and add the same App Group (use `PlannerWidgets.entitlements`).
4. Target membership:
   | File | Runner | PlannerWidgets |
   |---|---|---|
   | `Shared/PlannerState.swift` | ✔ | ✔ |
   | `Shared/PlannerActivityAttributes.swift` | ✔ | ✔ |
   | `Shared/LockScreenIntents.swift` | ✔ | ✔ |
   | `Shared/PlannerIntents.swift` | ✔ | ✔ |
   | `Runner/LiveActivityManager.swift`, `Runner/ReminderManager.swift`, `Runner/AppDelegate.swift` | ✔ | |
5. Runner `Info.plist`: add `NSSupportsLiveActivities` = YES.
5b. App icon: the folder `ios/Runner/Assets.xcassets/AppIcon.appiconset` (1024 px icon + `Contents.json`) replaces the template's. Reminders need no extra Info.plist keys; iOS asks for notification permission the first time you set one.
6. If your template uses UIScene / an implicit engine, move the channel registration in `AppDelegate.swift` into `didInitializeImplicitFlutterEngine`.
7. Run on a device (Live Activities need iOS 17 hardware or simulator), add the Planner widget, then in the app turn on "Lock Screen card".

## 4. Smoke test (do this on both platforms)
1. Launch: you see 3 categories with sample tasks.
2. Tick a task in the app → it shows in the widget and lock-screen card.
3. Tick a task in the widget → open the app → it appears under Completed Tasks.
4. Change pages with the arrows → no crash, rows change.
5. Toggle dark mode → all surfaces stay readable.

## What the app does now
- **Customisation (Settings):**
  - Theme: Auto, Light or Dark. Accent colour: six choices (violet, blue, teal, green, orange, pink).
  - Texts: app title (also shown on the widgets and lock screen), the Completed bar label, the empty-list message and the new-task placeholder.
  - Lists: add, reorder and delete your own lists; rename and restyle any list (including the three built-in ones, which can't be deleted). Each list has its own icon, colour, optional daily reset hour, and carry-over choice.
- Tasks in Important / Daily / Tasks plus your own categories; tap a ring to complete, tap a title to edit, swipe to delete.
- Edit sheet: title, tag, category, priority, **due date** (date picker) and **reminder** (date and time picker). Reminders are real notifications (AlarmManager on Android, local notifications on iOS) and are cancelled when you complete or delete the task, including completing from a widget.
- Overdue due dates show in red.
- Home widgets and lock-screen cards keep a heading from being stranded at the bottom of a page.
- Android app icon (adaptive, themed on Android 13+), a splash screen and a widget preview image; iOS icon included.
- Appearance setting: Auto, Light or Dark.

## Known limits
- A Live Activity is capped near 160 pt tall, so the iPhone Lock Screen card shows 4 rows per page, shorter than the mockup.
- iOS ends a Live Activity after about 8 hours; the app restarts it when opened.
- Android may ask the user to unlock before a lock-screen tap registers; users on Android 14+ can swipe the card away (the app re-posts it).
- Android reminders use inexact alarms (they can fire a few minutes late in battery saver); iOS reminders are on time.
- Reminders fire once and aren't repeated for Daily Tasks.
- iPhone uses Flutter's default launch screen (only Android has the custom splash).
- Home widgets and the lock screen share one `currentPage`.
- Colours and icons you pick apply inside the app. Widgets and the lock-screen card keep their fixed look and show your custom title and list names.
- Nothing here has been compiled by me; expect a few small fixes on the first build.

## Legal
- `LICENSE`: all rights reserved by default. Edit the holder name there and in `lib/legal.dart` (one constant) before publishing.
- `THIRD_PARTY_NOTICES.md`: open-source components and their licenses. The app also shows them in Settings > About and licenses.
- This is a practical checklist, not legal advice. Before a public release, check that the name "Planner" is free to use in the app stores and in your country (many apps share it).

## Troubleshooting
See `TROUBLESHOOTING.md`. In the app, Settings > Diagnostics shows sync and reminder status you can copy and send; if startup fails the app shows the error on screen.
