# Troubleshooting

Find your symptom, try the fix, and if it still fails send me the text from **Settings > Diagnostics** (tap Copy) plus the exact error.

## Build problems (Android, GitHub Actions)
| Symptom | Likely cause | Fix |
|---|---|---|
| `Duplicate class ... MainActivity` or "Redeclaration: MainActivity" | The template's own MainActivity is still there | `tool/bootstrap_android.py` deletes it; if you copied files by hand, delete `kotlin/com/planner/planner/MainActivity.kt` |
| `Unresolved reference: NotificationCompat` or `androidx.core` | core-ktx missing | Add `implementation("androidx.core:core-ktx:1.13.1")` to `android/app/build.gradle(.kts)` |
| `Unresolved reference: R` | Wrong package or namespace | `namespace` and `applicationId` must be `com.planner.app` |
| Manifest merger failed, "exported" | A receiver lacks `android:exported` | Use `AndroidManifest.additions.xml` as is |
| `minSdkVersion 21 cannot be smaller than 26` style errors | Template minSdk too low | Set `minSdk = 26` (the bootstrap script does this) |
| Analyze step red, build green | Warnings or lint | Send me the first 20 lines of `analyze.log` |
| Tests fail with a SQLite or `libsqlite3` error | Host is missing SQLite | The workflow installs `libsqlite3-dev`; on your own computer install SQLite |

## Build problems (iPhone, Xcode)
| Symptom | Fix |
|---|---|
| "only available in iOS 16.1 or newer" | Set Runner and the widget extension deployment target to 17.0 |
| `Cannot find 'PlannerStorage' in scope` | The Swift file isn't in that target; check the membership table in README |
| "No such module ActivityKit" in Runner | Runner deployment target is below 16.1 |
| Widget shows "Open Planner to get started" | App Group id differs between Runner and extension; both must be `group.com.planner.app` |

## App problems
| Symptom | Likely cause | Fix |
|---|---|---|
| App shows "Planner could not start" | Database or startup error | Tap Copy and send me the text; Try again may help |
| Widget never appears in the list | Build didn't include the receiver | Check the manifest has `PlannerWidgetProvider` and the `planner_widget_info` resource |
| Widget shows old tasks | Widget not refreshed | Open the app once; check Diagnostics "Shared snapshot" says tasks > 0 |
| Tapping a widget checkmark does nothing | Receiver or App Group problem | Android: check `PlannerActionReceiver` is in the manifest. iPhone: App Group on both targets |
| App doesn't show a change made in a widget | Merge happens when the app opens | Open the app; the change should appear. If not, send Diagnostics |
| Lock Screen card missing (Android) | Notifications off, or lock screen hides content | Allow notifications for Planner; Settings > Notifications > Lock screen > show content |
| Lock Screen card missing (iPhone) | Live Activities disabled | Settings > Planner > Live Activities on; Runner `NSSupportsLiveActivities` = YES; iOS 17+ |
| Live Activity vanished after hours | iOS ends it after about 8 hours | Open the app; it restarts |
| Reminder didn't fire (Android) | Notification permission denied, or battery saver delaying alarms | Allow notifications; exclude Planner from battery optimization |
| Reminder didn't fire (iPhone) | Notification permission denied, or Focus mode | Settings > Notifications > Planner; check Focus |
| A list didn't reset | Resets happen when the app opens after that list's reset hour, and only for lists with "Reset every day" on | Open the app; Settings > Lists > tap the list > check the switch and hour (Diagnostics shows the active resets) |
| My custom title isn't on the widget | Widgets refresh after the app publishes | Open the app once, or change the title again; check Diagnostics shows a shared snapshot |
| Completed a task in the widget but it still rings later | Task was completed from a widget after a reminder was set | Open the app once so it cancels the reminder (Android also skips already-done tasks) |

## Collecting a good bug report
1. Settings > Diagnostics > Copy.
2. What you tapped, what you expected, what happened.
3. Phone model and Android or iOS version.
4. For build errors: the first `error:` line and about 20 lines around it.
