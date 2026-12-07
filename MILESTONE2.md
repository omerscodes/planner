# Milestone 2: Home Screen Widgets

## Files
- `lib/sync_bridge.dart` (updated): reloads both widgets after every publish
- `ios/Shared/PlannerState.swift`, `ios/Shared/PlannerIntents.swift`
- `ios/PlannerWidgets/PlannerWidget.swift` (Medium + Large)
- `android/app/src/main/kotlin/com/planner/app/`: `PlannerState.kt`, `PlannerActionReceiver.kt`, `PlannerWidgetProvider.kt`
- `android/app/src/main/res/`: `layout/widget_planner.xml`, `xml/planner_widget_info.xml`, 5 drawables, `values/` + `values-night/` colors, `values/strings_widget.xml`

## iOS steps (Xcode)
1. File → New → Target → Widget Extension, name `PlannerWidgets` (untick Live Activity for now; Milestone 3 adds it). Delete the generated Swift files and use `PlannerWidget.swift`.
2. Add App Groups = `group.com.planner.app` to the extension target.
3. Add `ios/Shared/PlannerState.swift` and `PlannerIntents.swift` to the **PlannerWidgets** target membership.
4. Deployment target 17.0 for the extension.

## Android steps
1. Make sure `applicationId` and `namespace` are `com.planner.app` (or change the package lines in the three Kotlin files).
2. Inside `<application>` in `AndroidManifest.xml`:
```xml
<receiver android:name=".PlannerWidgetProvider" android:exported="true">
    <intent-filter>
        <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
    </intent-filter>
    <meta-data android:name="android.appwidget.provider"
               android:resource="@xml/planner_widget_info" />
</receiver>
<receiver android:name=".PlannerActionReceiver" android:exported="false" />
```

## Behavior
- Tapping a ring toggles `isDone` in `planner_state_json`, then the widget redraws. The app is not launched, and the main app merges the change on resume.
- Up / down (iOS) and the chevrons (Android) change `currentPage`. Pages hold 10 rows (iOS Large), 4 (iOS Medium) and 7 (Android); the page is clamped per widget.
- Done tasks stay visible in widgets (struck through) so they can be un-checked there. The Flutter list moves them to Completed Tasks instead.
- Android row slots are fixed at 7, so very small resizes clip the bottom rows.
- Widget taps can't trigger app haptics. iOS gives its own system feedback.
