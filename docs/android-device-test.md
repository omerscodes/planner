# Phase 3 — Android physical-phone acceptance

The CI emulator is a reference Android device, not a Samsung/Xiaomi/etc.

Phase 3A uses durable Android snapshot commits before journal acknowledgment; task rows and checkmarks both send immutable PendingIntents; foreground polling drains pending actions even in split-screen; independent refresh attempts recover widgets, card and reset alarms; reminder reconciliation repairs native alarm records; checksummed local backup slots detect corrupted JSON. App-private backups are not Android automatic cloud backups. The app does not bypass authentication, force-stop or OEM battery policy. Due alarms remain best effort; missed recent alarms can retry for up to 24h if the state is temporarily unavailable. Native tests run only on a disposable emulator. Do not run the instrumentation fixture suite on a real phone with personal Planner data.

## Install the correct build (December 2026 update)

**Before installing on a certified physical Android phone:** check and register the intended application ID `com.planner.app` in the owner’s Google Play Console. Google's Android developer verification can require proof of a previously observed signing key if the package was installed on a certified device before the Play app is created. The QA private key was disposable and is unavailable. If registration is blocked, pause and follow [Google’s official package registration process](https://support.google.com/googleplay/android-developer/answer/16984799). No package-ID change, identity declaration, or signing-key choice should be made without the owner. Prefer the approved Play-delivered internal test build when available.

1. Once package registration and the chosen test signing path have been confirmed, use the exact verified 1.0.0+5 release QA APK cited in [the final regression report](ANDROID_FINAL_REGRESSION_CAMPAIGN.md) and [final Play review](GOOGLE_PLAY_FINAL_COMPLIANCE_REVIEW.md), or the later approved Play-delivered test build. Do not substitute a fresh debug or differently signed QA build; do not upload a QA-signed APK/AAB to Play.
2. For authorized local QA sideloading only, download from your trusted artifact source, verify the recorded checksum, and open the APK with Files. Permit installation from that source temporarily if Android requests it, then restore the setting. Do not disable security protections.
3. Alternatively use Android SDK platform-tools to install the verified APK with `adb install -r <verified-apk-file>`. If an existing app has a different signing key, stop. Do not uninstall or clear storage to resolve that error without preserving important data.
4. Launch Planner. Record the phone model, OS, artifact/run ID, signing path and notification permission. Use sample tasks, not sensitive tasks.

## Phase 3B automated coverage

Build 1.0.0+3 adds two-phase reminder registration and recovery for interrupted alarm scheduling, bounded retry for disabled notification channels and incomplete snapshots, and a native regression test. The CI matrix targets Android 11 (API 30), Android 14 (API 34), and Android 15 (API 35), running launch/relaunch and native tests on isolated emulators. The screen-capture verification also checks a real launcher interaction after Android kills the background app process; reopening the app must reconcile the durable action and acknowledge it. The matrix and new screenshots are test plans until their corresponding CI jobs succeed. No change is made to the visual design.

## Required checks

| ID | Action | Expected result |
|---|---|---|
| A01 | Launch; create a list and 10 sample tasks; edit, complete, undo, delete and restore a task | Correct list/counts, no dupes, undo restores expected item. |
| A02 | Switch theme, accent and custom title, close from Recents, reopen | Tasks and settings persist. |
| A03 | Enable airplane mode; add/edit tasks, restart app | Local actions work offline and survive restart. |
| W01 | Long-press home screen → Widgets → Planner; place and resize to 4×4 or larger | Widget loads; text is legible; no clipping at intended size. |
| W02 | Tap a widget checkmark twice without opening app, then toggle another task | Native actions appear promptly, final states match app on return. |
| W03 | Create >7 visible rows; page up/down at boundaries; test collapsed lists | No blank or unreachable pages; arrows and titles clear. |
| L01 | Home widget shortcut or Settings gear → Lock Screen card → explicitly tap Allow notifications if needed; lock phone | Card appears if system permits lock-screen notifications. Expand if needed. |
| L02 | Check an item and press Next on lock screen, then unlock and open app | If OS permits locked interactions, action persists once; otherwise device may require unlock. |
| L03 | Turn on Hide task titles outside Planner; check widget, expanded card, and reminder | Generic task labels and redacted custom list/app titles; no private titles appear. |
| L04 | Block Planner notifications in system settings, reopen diagnostics, then re-enable and return | Diagnostics shows blocked status; card reappears after allowing and reopening. |
| R01 | Schedule sample reminder 5–10 min ahead and leave app | One notification around due time; inexact scheduling can be delayed by Android. |
| R02 | Edit reminder to later time, or delete/complete task before due; keep screen off | No obsolete notification; current reminder only. |
| R04 | Disable only the Task reminders notification channel, schedule a near-future reminder, then re-enable it | No alert while blocked; recent pending reminder can retry after re-enabling (inexact timing). |
| R03 | Schedule a reminder far enough ahead, reboot, unlock, wait | Pending future reminder restored; Android may delay it. |
| D01 | Create custom list with reset at next local hour, mark one task done and leave one open; test carry-over on/off | When app/widget refreshes after boundary, completed resets once; incomplete remains or moves to Tasks per setting. |
| D02 | Repeat across normal midnight or a time-zone change; avoid changing clock if phone needs correct time | No duplicate resets; new local schedule respected. Reminders retain scheduled instant. |
| B01 | Swipe away app, screen off 30+ min; check widget/card and reminders | Background remains functional subject to OS restrictions. |
| B02 | Repeat with normal battery saver on (do not change optimizations initially) | Record actual delays or failed actions; OEM policy can restrict background delivery. |
| B03 | Force stop in Android app settings, then explicitly reopen | Android intentionally suspends alarms/background until launch; tasks survive and future alarms are restored on reopening. |
| P01 | Use app for 10 min with 50+ sample tasks, scroll rapidly, test large font/display scaling | Responsive interactions; no crash, substantial clipping, excessive heat or obvious drain. |
| P02 | Leave phone overnight with normal usage; review Settings → Battery → Planner | Record observed battery consumption and background restrictions; compare with normal baseline. |

## Report back

For additional emulator evidence, run **Actions → Android screen captures → Run workflow → verify**, explicitly providing the successful CI run ID of the exact APK. This tests real launcher/notification taps and records whether the secure keyguard permits a task action. An OS-blocked action is not proof of an app defect. For preview-tool-only pushes, CI may reuse the previous commit's identical app APK; otherwise it waits for the exact current commit's artifact.

In Planner, open Settings (gear) → **Diagnostics → Copy**. Share the output, phone model/OS, test ID, exact steps, expected vs actual, screenshot/video if helpful and clock time for reminder failures. The new diagnostics contain counts, notification/channel state and Android API version, not task or list titles. Avoid sharing real task contents or logs containing personal data. Do not clear storage or uninstall until data is preserved.

The physical acceptance gate is not passed until these checks are performed on a real phone. Do not claim exact alarm delivery; Android inexact alarms and secure lock-screen interactions are system/OEM dependent. 

## Phase 4A release-candidate functionality

Candidate 1.0.0+4 extends CI to API 36 (Android 16), while keeping API 30/34/35. The former API 30 journal-publication test now uses the production widget RemoteViews PendingIntent rather than a raw test-only broadcast; the earlier API 30 real-click test had passed. Results must be checked on the new CI run, not inferred from the previous run.

- Settings → Widget and lock-screen setup contains manual instructions and an optional launcher pin request. Confirm placement in the launcher; requesting a pin is not proof that it was accepted.
- Due daily resets execute before new in-app mutations; changing the clock backward or adjusting the reset hour cannot repeat a previous logical day. The native reset alarm computes the next day's local boundary independently of DST normalization.
- A missing first-run marker or built-in list no longer causes reseeding or hidden tasks. Invalid native snapshots are rejected before replacing the previous valid state. Android manifests explicitly exclude app data from automatic backups/transfers; the app's two local checkpoint slots remain in app-private storage. Uninstalling or clearing storage may erase everything.
- Multiple native actions are reconciled in order with durable receipts; reminder side effects are coalesced to the final task state. The widget and lock card render one native state per refresh. The test suite includes a 200-task concurrent-edit/restart case.
- The upgrade job uses two actual debug APKs signed with a disposable CI-only key, completes a task inside the older app, records a separate real home-widget action, installs the candidate with `adb install -r`, and checks both changes and task/list preservation. It must not be run on a personal phone. CI can also be manually dispatched with an earlier run ID as a baseline. An unavailable baseline is explicitly reported rather than claimed as a passed upgrade.
- Android compatibility artifacts include measured startup times, memory, rendering and short background battery observations. These are not device-specific battery guarantees. Overnight idle, Doze, actual reboot, OEM battery settings and secure-keyguard policy still require physical QA.

No production signing, store registration, release submission, or iOS release changes are included in this phase.


## Accessibility acceptance (Android)

The automated accessibility suite verifies Flutter semantics and labeled controls,
48dp targets on the home page, AA contrast for both themes/all accents, keyboard
completion, gesture-independent reorder/delete and 200% font layouts. Native
RemoteViews tests verify labels and focusability, 48dp targets, pagination at
large font settings and privacy redaction. Android UIAutomator checks the actual
home/edit/completed screens at normal and 200% font sizes; it does not export
text-field hintText or reproduce TalkBack speech. Consult CI for actual results.

Use a real phone for these remaining checks, with sample data:

| ID | Action | Expected result |
|---|---|---|
| AX01 | Settings → Accessibility → TalkBack; navigate Planner by swiping right/left, double-tap controls | Logical focus order; unique meaningful labels; task status spoken, no duplicate task actions; complete/restore/edit/delete/undo all reachable. |
| AX02 | Open add/edit task, list editor and custom title prompt with TalkBack; type and save | Input name announced, value editable and errors announced; keyboard and submit accessible. |
| AX03 | Repeat with 200% font (largest available) and larger display size; in both themes | Text flows without overlap; scroll to all controls; task names and status clear; widget/card may paginate with fewer rows. |
| AX04 | Add and resize Planner widget; navigate task, page and open actions using TalkBack | Labeled focus targets and next/previous boundary states; completion updates without opening Planner. |
| AX05 | Enable the lock-screen card and lock the device; expand it and navigate with TalkBack | Titles, checked state, page indicator and actions readable where Android permits; secure lock screen must not be bypassed. |
| AX06 | Enable Hide task titles and repeat widget/card/reminder checks | No real task/list/custom app titles announced or visible on private surfaces. |
| AX07 | Test Switch Access or external keyboard (as available), and Android Accessibility Scanner | Core actions operable without swipe-only gestures; record focus, contrast and touch target warnings for review. |

Record phone model, OS, APK/run ID, accessibility service and font/display-size
settings, pass/fail per AX test and reproduction steps. Accessibility sign-off
requires actual assistive-service testing on a phone; emulator success alone is
not a universal accessibility certification.

### First-use usability regression (new candidate)

On a fresh disposable test installation, the inline welcome guide identifies example tasks. Choose **Keep examples** to retain the existing scripted fixture, or **Remove examples** to start empty (modified examples and personal tasks must remain). From Home, the widget icon immediately opens **On your phone**; the same section is first in Settings (gear icon). Check the home-screen widget status before and after accepting a launcher pin request; when unsupported, follow manual Widgets instructions. Enable **Lock Screen card** (no automatic permission prompt), explicitly tap **Allow notifications**, deny and verify Planner reports Android's blocked state. Create and complete tasks with notifications denied. Explicitly grant later, check automatic status refresh, then validate the actual secure lock screen. Android 12 and earlier use app notification settings rather than a runtime prompt. Review the expandable [phone-specific help](ANDROID_FIRST_USE_SETUP.md). **Hide task titles outside Planner** covers widget, lock-screen card and reminders, not the app itself. Completed Tasks now confirms bulk clear; test Cancel, restoration, and protection of recurring tasks.
