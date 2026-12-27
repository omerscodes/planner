# Planner Android — final automated regression campaign

Date: 26 December 2026 (Israel local time; CI evidence logs use UTC).
Version: 1.0.0+5; package `com.planner.app`; min SDK 26, target SDK 36.
Requested source: [4f91f530be729f14ecae0f36dee97087454ada03](https://github.com/omerscodes/planner/commit/4f91f530be729f14ecae0f36dee97087454ada03).
Campaign source: [4f9435710325e2824f5798efa96c3dda4d882f38](https://github.com/omerscodes/planner/commit/4f9435710325e2824f5798efa96c3dda4d882f38). The diff contains only the campaign marker and six GitHub workflow files. Every changed blob was read back and hash-checked. App, resource, database, native code, dependency and test assertions are unchanged. The workflow marker triggers each applicable suite, and expanded compatibility waits for the exact SHA's completed debug and release artifacts, validates provenance and checks release hashes. The upgrade test is pinned to run 51925001607 (pre-first-use-setup build, artifact still available), not a reinstall of the doc-only baseline.

## Evidence index

| Workflow | Run |
|---|---|
| CI — Flutter, time zones, API 34 UI/native, API 30/35/36, in-place upgrade | [52006758958](https://github.com/omerscodes/planner/actions/runs/52006758958) |
| Release readiness — build, dependency/security/license checks, release runtime | [52006758955](https://github.com/omerscodes/planner/actions/runs/52006758955) |
| Background/synchronization stress | [52006758912](https://github.com/omerscodes/planner/actions/runs/52006758912) |
| Independent accessibility and usability | [52006758927](https://github.com/omerscodes/planner/actions/runs/52006758927) |
| Expanded compatibility | [52006758980](https://github.com/omerscodes/planner/actions/runs/52006758980) |
| Emulator screenshot/widget/card verification | [52006759047](https://github.com/omerscodes/planner/actions/runs/52006759047) |

## Build, data and security results

- Fresh release CI ran 131/131 Flutter/Dart tests, both opposite-time-zone checks, 26/26 Python tests; build and compiled bundle audit passed. Main CI independently passed analysis (errors/warnings gate) and all 131 tests, both time-zone checks and debug build. The suite includes database rollback/SIGKILL, damaged snapshots, 5,000 tasks and 1,200 native actions, duplicate/invalid input, local calendar resets, reminders, recovery, UI, accessibility, and in-app license/privacy policy.
- Separate Dart SQLite stress test passed with 500 tasks, 600 journal actions, 24 concurrent queued app writes, three real database reopens and exact identity/state assertions.
- Independent [accessibility](https://github.com/omerscodes/planner/actions/runs/52006758927/artifacts/17934747428) (14 checks) and [usability](https://github.com/omerscodes/planner/actions/runs/52006758927/artifacts/17935023582) (8 checks) passed, including actual permission denial/grant and privacy. Source JSON confirms exact campaign SHA.
- [QA release artifact](https://github.com/omerscodes/planner/actions/runs/52006758955/artifacts/17935610833): package/version and SDK verified, non-debuggable, cleartext and backup disabled, private Planner receivers, no unexpected permissions, all 27 compiled storage-domain exclusions; arm64 and x86_64 ELF load segments have 65536-byte alignment. AAB SHA-256 `a2ae9e283d57e1f1f4fc8d0c63104ff460f52681fb00270f059940f499f7fe7b` (51,862,575 bytes); universal QA APK SHA-256 `cd2ff4d5e8c8d00e74d44a294b1a1f6843e84749a139fa965aa18077e4836229` (52,501,811 bytes). QA key only; do not upload to Google Play.
- Release-runtime [API 36 / 4 KB](https://github.com/omerscodes/planner/actions/runs/52006758955/artifacts/17935725075) and [API 35 / 16 KB](https://github.com/omerscodes/planner/actions/runs/52006758955/artifacts/17935038408) both passed with identical universal APK hash and measured page sizes, task persistence after force-stop, rejected release run-as and rejected external toggle.
- [Security results](https://github.com/omerscodes/planner/actions/runs/52006758955/artifacts/17934633834): OSV exact inventory 48 hosted Pub + 49 Maven runtime = 97 versioned coordinates; no known advisory matches. Gitleaks no matches in source and 76 reachable commits. This is scoped scanning, not certification of absence of vulnerabilities. Release license/inventory and packaged notices checks passed. Static native alignment is not physical ARM runtime testing.
- Background [API 30 / 4 KB](https://github.com/omerscodes/planner/actions/runs/52006758912/artifacts/17934494693) passed: 4 native stress tests, 494 concurrent toggles across stress sets, 1,000 task capacity, 48 reminder records, journal recovery, actual reboot, 20 pending actions, deep Doze/battery saver and reminder delivery/consumption (delivery after idle in this run), 60 background RemoteViews clicks over 3 cycles, and SQLite integrity/state verification.
- Initial API 35/16 KB background stress attempt [artifact](https://github.com/omerscodes/planner/actions/runs/52006758912/artifacts/17935510624): all 4 native stress tests passed, then Flutter initialization observation failed because the final UIAutomator XML displayed an Android-owned modal “Pixel Launcher isn't responding.” Logcat shows Planner fully drawn in 1.64 seconds and resumed, without a Planner fatal exception. Google Wellbeing also crashed earlier in the emulator. Classification: emulator/UI obstruction, not evidence of a production defect. Do not count the incomplete end-to-end attempt as passed; retried on a fresh emulator; see final result below. Earlier phase's API 35/16 KB release infrastructure failures (system_server SIGSEGV and package-service broken pipe) were resolved by the successful subsequent release run 51999506609 and this campaign's fresh release-runtime result.

## Full expanded Android compatibility matrix

The [source provenance artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17935561330) independently confirms the exact campaign SHA for both CI and release builds and empty source diffs. Every downloaded profile's summary records both releaseExit=0 and debugNativeExit=0. Each release result independently confirms measured API and memory page size, task completion persisted, rejected run-as and external toggle, and the same universal APK SHA-256 as above. Each native log reports OK (31 tests); no partial instrumentation run was accepted.

| API | Actual kernel page size | Release runtime | Debug/native | Download evidence |
|---|---:|---|---|---|
| 26 | 4096 | PASS | 31/31 | [artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17936060011) |
| 27 | 4096 | PASS | 31/31 | [artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17935476303) |
| 28 | 4096 | PASS | 31/31 | [artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17935612837) |
| 29 | 4096 | PASS | 31/31 | [artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17935765495) |
| 30 | 4096 | PASS | 31/31 | [artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17935472074) |
| 31 | 4096 | PASS | 31/31 | [artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17934654945) |
| 32 | 4096 | PASS | 31/31 | [artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17935756241) |
| 33 | 4096 | PASS | 31/31 | [artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17934997445) |
| 34 | 4096 | PASS | 31/31 | [artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17934993570) |
| 35 | 4096 | PASS | 31/31 | [artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17934434170) |
| 35 | 16384 | PASS | 31/31 | [artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17935705853) |
| 36 | 4096 | PASS | 31/31 | [artifact](https://github.com/omerscodes/planner/actions/runs/52006758980/artifacts/17935311734) |

**12/12 profiles, 372/372 native test executions, 12/12 release-runtime scenarios.** All emulators use x86_64. No inference of coverage for 16 KB profiles not available in this matrix, physical ARM, OEM firmwares, or API levels outside 26–36.

## Main, independent, and upgrade tests

- Main CI: fresh analyzer gate, 131/131 Flutter/Dart tests, both time-zone cases, API 34 [artifact](https://github.com/omerscodes/planner/actions/runs/52006758958/artifacts/17935292033): native XML tests=31 failures=0 errors=0 skipped=0, 14/14 accessibility checks and 8/8 usability checks. Source-identical independent UI run also passed all checks.
- Standard compatibility smoke / full native integration jobs on [API 30](https://github.com/omerscodes/planner/actions/runs/52006758958/artifacts/17935114262), [API 35](https://github.com/omerscodes/planner/actions/runs/52006758958/artifacts/17935402175), and [API 36](https://github.com/omerscodes/planner/actions/runs/52006758958/artifacts/17934754376) all passed. Together with main and expanded tests, these are 16 successful executions of the same 31-case native integration suite, i.e. 496 passing case executions, not 496 distinct tests.
- [In-place update evidence](https://github.com/omerscodes/planner/actions/runs/52006758958/artifacts/17935775596): pinned baseline run 51925001607, baseline/candidate versionCode 5. Existing completion, task IDs, lists, and pending real native widget action survived; this is a debug-signed in-place binary update, not a Play-signed production version increment.
- [Actual launcher/keyguard evidence](https://github.com/omerscodes/planner/actions/runs/52006759047/artifacts/17935267329): confirms app-reported widget placement, accessible real launcher check/page taps, real notification check/page taps, and secure-keyguard action status `persisted-while-locked` on the API 34 emulator. Device/OEM privacy policy can still block content/actions.
- [API 36 background evidence](https://github.com/omerscodes/planner/actions/runs/52006758912/artifacts/17935591258): all four native stress tests and end-to-end reboot/Doze/background clicks/SQLite checks passed; reminder delivered after idle, not guaranteed during idle.
- Repeat-run accounting: 131 unique Flutter/Dart cases run twice (262 case executions); the calendar round-trip was re-executed in each of two time zones on both CI and release; 26 Python checks run locally and in release CI (52 case executions); standalone stress Dart case passed. The release's isolated durable checkpoint comparison also passed both runs: 1,000-task median on the same CI runner was 59.649 ms for the historical DB implementation vs 20.836 ms for the current one (p90 65.221 vs 26.382 ms). Benchmark only, not an Android phone latency measurement.

## Failure investigation and final stress rerun

[Clean API 35/16 KB retry artifact](https://github.com/omerscodes/planner/actions/runs/52006758912/artifacts/17935935440), job 160803745148: PASS, measured 16384-byte kernel pages, all four native stress cases, genuine reboot and 20 pending actions retained, actual reminder delivered/consumed after leaving deep idle, 60 persistent background clicks over 3 SQLite verification cycles. The target APK SHA-256 `daded7634c67db800478e74425860f70efb1c88949cb0e9c55b9ec08429cb684` and test APK SHA-256 `598901c5790e4ec4cc1b38544f0e7e332d1b0c739eb5d901ca66337d94125935` match the first (interrupted) attempt and the other two profiles. No tests, assertions, app code, or limits were weakened. We retained the first failed artifact, reproduced with a new emulator and confirmed success on unchanged binaries. GitHub rejected the initial job retry request while other jobs in the same workflow were active; retry was successfully requested once the workflow finished.

Final stress: 3/3 profiles fully passed, 12/12 native stress case executions in the three successful end-to-end runs (four further native cases also passed before the initial launcher-ANR interruption). Each profile has seven recorded scenario/check entries. The earlier APK test-driver typo in phase 14 was already corrected (commit 09ce1b9) and the fresh usability runs did not reproduce it.

## Final disposition

**All requested automated Android suites have a completed successful result.** All 12 expanded profiles, two standalone release-runtime profiles, three standard compatibility profiles, main API 34 integration, three completed background stress profiles, independent UI, launcher/lock-card verification, security/packaging checks and in-place upgrade passed. No reproducible Planner production defect was identified in this campaign. No application code change was justified; only the reusable campaign orchestration was added. The one failed end-to-end attempt is retained with its emulator diagnosis and unchanged-binary successful retry. No known unresolved automated Android failures at cutoff.

Scope notes: the unrelated macOS/Swift shared-state job was cancelled by CI and is NOT reported as passed; iOS is outside the requested Android scope. Production-signing/upload job was intentionally skipped. Android lint/analyzer info-level diagnostics are nonfatal by existing workflow policy; tests were not relaxed. CI emitted the existing Node 20 action-runtime migration notice (runner uses Node 24); scheduled workflow dependency maintenance is sensible, but no action pins or app dependencies were changed merely to remove this warning. OSV, Gitleaks, release audit and license gate do not guarantee exhaustive security or legal clearance. The real emulator tests use x86_64; arm64 alignment was statically inspected, but real ARM runtime and OEM-specific behavior are not established.

## Physical Android test and publication gates (not executed)

Use dummy data on a borrowed phone or a consenting tester's device, preferably Pixel and Samsung Galaxy, and ideally a Xiaomi/Redmi/POCO or another OEM with distinct background/lock-screen settings. Include a 16 KB physical device where available.  **27 Dec 2026 update:** before any certified-phone sideload, check/register the intended package and confirm the signing path as explained in the [final Play compliance review](GOOGLE_PLAY_FINAL_COMPLIANCE_REVIEW.md). Only then use the approved QA APK (disposable signature; do not upload to Play) or Play-delivered test build.

1. Clean APK install/launch and first-use flow; create/edit/complete/restore tasks and lists, duplicate/long/Unicode text, permission denial/dismissal/permanent denial and later grant through Settings. Check large fonts, landscape/small displays, TalkBack and keyboard.
2. Actually place, resize and remove home-screen widget; repeatedly check/uncheck and page while app is backgrounded, run simultaneous in-app/card/widget edits, then reopen and confirm exact task identities/state.
3. Enable card, select secure PIN/biometrics, test real locked/unlocked expansion and completion/paging without opening the app wherever OS permits, privacy title masking and stale-action behavior. OS may require authentication or hide content; never bypass secure lock.
4. Verify reminder delivery with notification channels and privacy, screen off, normal battery policy, battery saver, Doze, OEM app-specific sleeping restrictions, force-stop/reopen, actual reboot and first unlock. Test midnight/custom reset hour, daylight-saving and timezone transitions; inexact alarms can be delayed by Android.
5. Confirm data persistence after rapid actions, unexpected app termination, device restart and deliberate upgrade on test data; assess performance/battery over hours/days. Verify device transfer/restore exclusion and privacy with synthetic sensitive task names.
6. Complete owner-approved developer name/contact, legal/asset ownership confirmation, public privacy policy, Play signing/configuration, Play internal/closed test and pre-launch report as applicable. Test an actual production-version increment and Play-signed update after upload-key handling is configured; the current debug same-versionCode upgrade is not that test. No Play production release or physical-device testing was performed.

Do not call this a zero-defect guarantee or Google Play approval. The automated release candidate is ready for physical QA, with all observed Android regression suites green after the documented retry.
