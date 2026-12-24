# Planner: Section 1, Architecture & Native Setup Plan

## Folder structure
```
planner/
├─ pubspec.yaml
├─ lib/
│  ├─ main.dart            app shell, resume hook
│  ├─ models.dart          Category, Task (JSON + SQLite mapping)
│  ├─ db.dart              sqflite storage (categories, tasks, meta)
│  ├─ sync_bridge.dart     planner_state_json read/write/parse
│  ├─ store.dart           state, reconcile, daily reset, mutations
│  ├─ theme.dart           light/dark tokens
│  └─ ui/home_page.dart, ui/sheets.dart
├─ ios/
│  ├─ Runner/Runner.entitlements          (App Group)
│  ├─ PlannerWidgets/                     (Widget Extension, Milestone 2/3)
│  └─ Shared/PlannerState.swift           (Codable model + App Group store)
└─ android/app/src/main/
   ├─ AndroidManifest.xml
   └─ kotlin/com/planner/app/             (widget provider, receivers; M2/M3)
```

## Sync flow
1. Every app mutation writes SQLite, then republishes `planner_state_json` (and stores the exact string as `lastWrittenJson`).
2. Native actions (AppIntent / BroadcastReceiver) edit only `isDone` and `currentPage` in the shared snapshot.
3. On app resume, if the shared string differs from `lastWrittenJson`, the app merges those two fields into SQLite, then runs the daily reset and republishes.

Storage locations: iOS `UserDefaults(suiteName: "group.com.planner.app")`; Android the `HomeWidgetPreferences` SharedPreferences file retained from the original widget integration (native code reads and writes the same name for upgrades).

## iOS setup (iOS 17+)
1. Runner target: Signing & Capabilities → App Groups → `group.com.planner.app`.
   `Runner.entitlements`:
   ```xml
   <key>com.apple.security.application-groups</key>
   <array><string>group.com.planner.app</string></array>
   ```
2. Add a Widget Extension target `PlannerWidgets` (include Live Activity), same App Group on that target.
3. `Runner/Info.plist`: `NSSupportsLiveActivities` = YES (and `NSSupportsLiveActivitiesFrequentUpdates` = YES).
4. AppIntents are used inside the widget extension (`Button(intent:)`), so they run without launching the app.
5. Add `HomeWidget` iOS app group ID in `Info.plist` as `AppGroupId` = `group.com.planner.app`.

Platform caveat: a card under the iOS lock-screen clock is a Live Activity, which the system ends after about 8 hours active (up to 12 on screen), so the app restarts it when it resumes.

## Android setup (API 26+, target 34+)
`AndroidManifest.xml` additions:
```xml
<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />

<receiver android:name=".PlannerWidgetProvider" android:exported="true">
  <intent-filter><action android:name="android.appwidget.action.APPWIDGET_UPDATE"/></intent-filter>
  <meta-data android:name="android.appwidget.provider" android:resource="@xml/planner_widget_info"/>
</receiver>
<receiver android:name=".PlannerActionReceiver" android:exported="false"/>
```
Lock-screen card: an ongoing notification on a channel created with `IMPORTANCE_LOW` and `setVisibility(NotificationCompat.VISIBILITY_PUBLIC)`; the user must also allow notification content on the lock screen. Android 13+ needs the runtime `POST_NOTIFICATIONS` grant.

## Assumption to confirm
Carry over: finished Daily tasks reset to undone each morning. Unfinished ones stay in Daily when the toggle is on, and move to Tasks when it is off. Nothing is deleted. Tell me if you want different semantics.
