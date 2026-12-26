# Milestone 3: Lock Screen Presence

## Files
- Flutter: `lib/lock_screen.dart` (new), `lib/store.dart` and `lib/ui/sheets.dart` (updated: "Lock Screen card" switch, off by default)
- iOS shared: `Shared/PlannerActivityAttributes.swift`, `Shared/LockScreenIntents.swift`
- iOS widget extension: `PlannerWidgets/PlannerLiveActivity.swift` (added to the bundle in `PlannerWidget.swift`)
- iOS Runner: `Runner/LiveActivityManager.swift`, `Runner/AppDelegate.swift`
- Android: `LockScreenCard.kt`, `PlannerBootReceiver.kt`, `MainActivity.kt` (replaces the default), `PlannerActionReceiver.kt` and `PlannerState.kt` (updated), `layout/lock_planner*.xml`, 8 drawables, `values/colors_lock.xml`

## iOS steps
1. Target membership: `PlannerActivityAttributes.swift` and `LockScreenIntents.swift` go in **both** Runner and PlannerWidgets. `PlannerState.swift` must also be in Runner now. LiveActivityIntents execute in the app's process.
2. Confirm `NSSupportsLiveActivities` = YES in Runner/Info.plist (from Section 1).
3. If your Flutter template uses UIScene / implicit engine, move the channel setup from `AppDelegate.swift` into `didInitializeImplicitFlutterEngine` using `engineBridge.pluginRegistry.registrar(forPlugin:)`.

## Android steps
Add to `AndroidManifest.xml` (the `<uses-permission>` lines go above `<application>`):
```xml
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />

<receiver android:name=".PlannerBootReceiver" android:exported="false">
    <intent-filter>
        <action android:name="android.intent.action.BOOT_COMPLETED" />
        <action android:name="android.intent.action.TIME_SET" />
        <action android:name="android.intent.action.TIMEZONE_CHANGED" />
        <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
    </intent-filter>
</receiver>
```
Set `android:name=".MainActivity"` on your activity if it isn't already.

## Behavior and limits
- Turning on "Lock Screen card" in settings starts the Live Activity (iOS) or posts the ongoing notification (Android; asks for notification permission on 13+).
- Taps update a durable Android action journal; the app applies it to SQLite and republishes the snapshot on resume. iOS uses legacy snapshot reconciliation.
- iOS: `<` `>` wrap around. Lock Screen Live Activities max out near 160 pt, so a page is 4 rows. The system ends an activity after about 8 hours; the app restarts it on resume if it is older than 6 hours.
- Android: "Next ›" wraps around, "Manage" and the title open the app. Rows per page are 5; the home widget fits 2–7 rows based on its available height. Whether a tap works on a *secure* lock screen without unlocking is controlled by the system, and many devices ask to unlock first. The user must also allow notification content on the lock screen. Users can dismiss ongoing notifications on Android 14+; the app re-posts it on resume.
- `currentPage` is one shared value, so surfaces with different page sizes (Home widget vs lock screen) can land on different rows for the same page number.

## Build checklist (from code review)
- **iOS Runner deployment target must be 17.0** (the widget extension too). The shared ActivityKit/AppIntents types need it, and Flutter's default target is lower, which fails with "only available in iOS 16.1 or newer".
- **Android: add `implementation("androidx.core:core-ktx:1.13.1")`** to `android/app/build.gradle(.kts)` dependencies. `NotificationCompat` comes from there and may not be on the classpath otherwise.
- **Android: delete the template's own `MainActivity.kt`** if it sits in a different package folder (for example `com/example/...`); two `MainActivity` classes break the build. Set `applicationId` and `namespace` to `com.planner.app`.
- Fixed in `store.dart`: swiping a task away now removes it from memory immediately. Before, Flutter's debug check "dismissed Dismissible is still part of the tree" could fire.

## Tests
`test/store_test.dart` covers seeding, the JSON contract, widget-to-app merge on resume, daily reset (hour boundary, carry over on/off), and category rules. Run `flutter pub get && flutter test`. It uses `sqflite_common_ffi`, so it needs a SQLite library on the host (present on macOS and most Linux; on Windows add `sqlite3.dll`).
