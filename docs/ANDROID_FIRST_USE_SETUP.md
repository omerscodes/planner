# Android first-time setup — 26 December 2026

Baseline: 68d686b9bde3cb4d5d9bf65e9571ac95d0a49c2b (Planner 1.0.0+5).

## User-facing flow

1. Open Planner. Tap **+**, enter a title, select a list and save. Tap a title to edit it or a circle to complete it; no registration or permission is needed. Keeping or removing original example tasks remains optional.
2. Open the widget shortcut on Home or the top of Settings. Phone setup is optional. For sensitive names, enable **Hide task titles outside Planner** before placing a widget or enabling the lock-screen card.
3. Choose **Widget and lock-screen setup → Add home widget**, confirm in the launcher and return to check actual widget count. If the launcher refuses, the request is cancelled, or no dialog appears, touch and hold empty home-screen space, select Widgets, find Planner and place/resize it. Notification permission is not required for the widget.
4. Turn on **Lock Screen card** if wanted. This updates the preference without requesting permission. On Android 13+ choose **Allow notifications** explicitly when runtime permission is missing. Decline or dismiss the system dialog and continue using Planner; an existing request is not repeated by saving a reminder or toggling the card. On Android 12 and earlier, or if no further prompt appears, use **Android notification settings** to change app and channel preferences. The app-settings intent has an app-details fallback.
5. Allow the card notification channel and lock-screen notifications including silent ones if desired, then expand the Planner notification. The card is a native ongoing notification, not a general Android lock-screen widget. Posting does not establish whether the device shows the contents or allows actions while securely locked.
6. Use a reminder date and time if desired. The editor offers the same optional explicit notification action while leaving Save independent of permission. Android may delay inexact reminders; the reminder date and task still save if notifications are denied.
7. Privacy mode masks task, list and custom app titles on widget/card/reminders, while leaving the task visible inside Planner. The device's own notification privacy controls also apply.

## Manufacturer and OS help

The expandable in-app Phone-specific help gives search terms and likely settings paths, not assumed identical OEM interfaces. Pixel/standard Android: look for lock-screen notifications, silent notifications and full notification list; Galaxy: Notifications → Lock screen notifications, cards/content, and app-specific Sleeping/Deep sleeping apps if alerts are delayed; Xiaomi/Redmi/POCO: lock-screen notifications (often Notifications & Control center or Notifications & status bar). Motorola/OnePlus/OPPO/realme and other devices: use Settings search for app notifications and lock-screen notifications; no unsupported vendor-specific intents. If updates stop after force-stop, reopen Planner. Keep normal battery settings unless a repeated problem calls for reviewing Planner's app-specific restriction. No prompt for battery exemption, exact alarms, overlay, accessibility, device-admin, location, contacts, sign-in or tracking. No disabling keyguard or removing data is recommended.

Official background/reference (checked 2026-12-26; paths vary by firmware and locale):
- Android notification permission: https://developer.android.com/develop/ui/compose/notifications/notification-permission
- Android notification controls, silent notifications and lock-screen privacy: https://support.google.com/android/answer/9079661
- Pixel widgets: https://support.google.com/pixelphone/answer/2781850
- Pixel lock screen: https://support.google.com/pixelphone/answer/16520562
- Samsung Galaxy notification controls: https://www.samsung.com/us/support/answer/ANS10002524/
- Samsung Galaxy sleeping apps: https://www.samsung.com/us/support/answer/ANS10003442/
- Xiaomi lock-screen notifications: https://www.mi.com/global/support/article/KA-33182/

## Technical changes and verification scope

- Native Android permission query distinguishes runtime permission missing, granted, and not required. Only the explicit request method may invoke the OS dialog; the method returns after the permission callback and refreshes the card; duplicate requests are prevented, and activity destruction resolves a pending request. User denial is not an app error.
- First-run and reminder text clarify optionality; existing theme, home, lists, database and widget design retained. No new permissions, dependencies, persisted user identifiers, tracking, migration or registration.
- Reuse actual widget instance count/channel status, keep manual fallback. No inference that notifications posted implies visible on a locked device.
- Regression tests cover no unsolicited permission call, explicit denial and subsequent grant, permission missing vs legacy/unknown states, save with denied permission, privacy and scrollable manufacturer help at 200% text size. Android UIAutomator tests actual permission dialog choice, saving and restoring tasks after denial, no new prompt on save or lock toggle, explicit retry/grant, and observed card status. Existing native/action/widget, release and background suites remain applicable.
- Actual test results are recorded separately below after execution. Emulator results do not verify all manufacturers or a human first-use study. Physical device tests must include denial/dismissal, permanent denial/system settings, older OS, actual launcher cancellation or unsupported pin, OEM notification visibility, font scale/TalkBack, and app-specific battery restrictions.


### Initial verification

The initial CI attempt at 5520e5f ran 131 Flutter/Dart tests (129 passed, 2 failed). The new 200% guide test found an actual AlertDialog overflow; the title and guide now share a scrollable viewport and the narrow/large-text dialog has wider available space. An existing Settings reorder test also attempted an off-screen tap as the optional setup section grew, so it now scrolls the outer settings list until the control is hit-testable. Both assertions remain enabled. Local audit-harness tests passed 26/26; store-material packaging completed successfully. Further results follow.

### Corrected source verification

Runtime source: d4887e2974ea928441d74d6c88801d3d6a969fde. All 13 changed source, test and documentation files were read back from GitHub and their blob hashes matched the local implementation.

- Flutter/Dart: 131/131 passed on the corrected source, including the 200% setup dialog and Settings reordering regressions. The release run also passed both opposite-time-zone calendar checks and built the test-signed Android App Bundle.
- Release dependency/security gate: passed. No release dependencies or manifest permissions were added.
- Local Python audit/runtime harness regressions: 26/26 passed.
- Previous first-use implementation (5520e5f) Android background stress: API 30 (4 KB), API 35 (16 KB), API 36 (4 KB) all passed ([run 51927026793](https://github.com/omerscodes/planner/actions/runs/51927026793)).
- The previous usability-audit baseline also passed Android API 30/35/36 and upgrade testing ([run 51925001607](https://github.com/omerscodes/planner/actions/runs/51925001607)); this is not a substitute for testing the corrected build.
- Main API 34 runtime ([run 51998405570](https://github.com/omerscodes/planner/actions/runs/51998405570)): all eight end-to-end usability checks passed, including the actual Android permission denial/grant sequence, task persistence/restore, card status, privacy, and scrolling manufacturer guidance. All 14 accessibility checks passed; native instrumentation reported 31 tests, zero failures/errors/skips. The evidence artifact is `planner-android-emulator-qa`.
- Dedicated API 34 UI job ([run 51998405430](https://github.com/omerscodes/planner/actions/runs/51998405430)): all 14 accessibility checks passed; the separate usability attempt reached and passed denial/save, then entered `MMy edited task` instead of the intended `My edited task` due to a missed simulated delete. The failure screenshot shows the actually entered title persisted correctly. The main run on the identical APK passed all eight usability checks. Test-driver commit 09ce1b9 waits for focus, clears and verifies the field, and verifies typed text before saving. No production source changed in that commit.
- Corrected source native background stress ([run 51998405510](https://github.com/omerscodes/planner/actions/runs/51998405510)): all three configurations passed (API 30/4 KB, API 35/16 KB, API 36/4 KB).
- Release API 36/4 KB runtime passed; API 35/16 KB first attempt was interrupted by an Android `system_server` SIGSEGV (PackageManager's ServiceIntentResolver), followed by a device transport restart. This was not a Planner process crash and does not count as a pass; a clean job retry was requested.
- Independent test-driver rerun ([run 51999506549](https://github.com/omerscodes/planner/actions/runs/51999506549)): both suites passed (eight usability and 14 accessibility checks). The downloaded usability result explicitly identifies the tested APK source as d4887e2974ea928441d74d6c88801d3d6a969fde.
- Expanded compatibility and upgrade ([run 51998405570](https://github.com/omerscodes/planner/actions/runs/51998405570)): all Android jobs passed (API 30, 35, 36 and in-place APK upgrade).
- Screenshot capture ([run 51998405419](https://github.com/omerscodes/planner/actions/runs/51998405419)): passed.
- Release API 35/16 KB retry on 51998405426 failed during installation with Android package service broken pipe, before application execution. A separate release workflow on the test-driver-only commit [51999506609](https://github.com/omerscodes/planner/actions/runs/51999506609) built the QA bundle successfully; at report cutoff its release runtime jobs were still running. The exact runtime source is unchanged. Do not represent these pending release checks as passed. Review the linked run for its final status.

Physical validation remains required: real OEM launcher/widget pin support, locked and unlocked actions, notification channel/lock-screen privacy controls, denied-forever permission/system settings, TalkBack and battery policies. The app neither bypasses Android keyguard nor guarantees exact notification delivery. iOS is not part of this Android phase, and no Google Play upload was performed.
