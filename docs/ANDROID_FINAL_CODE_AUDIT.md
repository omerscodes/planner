# Android pre-release source audit — 2026-12-25

Baseline GitHub revision: `321701b6e39d9d5a387d4a7e4b020252562b434e` on `feature/android-phase3-device-qa`.

## Scope and conclusions
Reviewed Flutter/Dart lifecycle, UI/dialogs, data models, persistence and migration, local checkpointing, privacy and native bridge, journal reconciliation, Kotlin task state, widgets/card, alarm delivery, boot/time-change restoration, permissions, manifest and Android resources, pinned dependencies, generated Gradle/signing and release verification, and existing QA suites. Planner is offline-only; there is no remote service or cross-device synchronization, and no foreground service is needed. Synchronization here means SQLite ↔ native widget, notification and journal state. No normal-screen appearance, public feature set, SQLite schema/version, native journal format or snapshot data contract was changed.

## Concrete findings and fixes

| Severity | Finding | Repair |
| --- | --- | --- |
| High | Android alarm could be armed before the new task or reopened state reached the native snapshot; a near-due alarm could be discarded against the old snapshot. Native scheduling failure was swallowed. | Stage newly scheduled Android reminders until canonical snapshot commit. Keep failed schedules staged for retry, filter against the latest tasks, and preserve the prior bounded lateness window. Explicitly cancel superseded/removed alarms and surface Android platform failures to the publish retry path. |
| Medium | Editing unrelated task fields could repeatedly re-arm an unchanged inexact alarm. Already-posted notices could survive missing cache records; an old alarm could fire even after the snapshot explicitly removed its reminder. | Preserve unchanged native alarms/tokens, re-arm on real boot/time restore, clean orphaned posted notices, suppress explicitly removed reminders, and check notification channel when cleaning legacy hash-based notification IDs. |
| Medium | Snapshot publication could throw before the guarded part of the operation even after the SQLite save; reload could partially replace in-memory state. | Include metadata/encoding in retry boundary; assign completed reload state together. |
| Medium | A process death after journal acknowledgment but before deleting SQLite receipts leaves unused rows indefinitely. | Startup retires only receipts absent from a successfully read native journal. Pending receipts remain durable and idempotent. |
| Medium | Reorder indices could be stale after an earlier queued deletion/reorder, causing wrong-list movement or a range exception. | Capture displayed list and target identities before queuing; validate bounds and tolerate removed neighbors. |
| Medium | Async initialization or mutations could notify a disposed ChangeNotifier; repeated init after success was unnecessary. | Guard disposed notifications and lifecycle work; make init idempotent. In-flight durable writes can still finish. |
| Medium | Stored dates beyond the picker range (e.g. after clock change) could trigger Flutter assertions; a late due-date result could call setState on a disposed sheet. | Clamp picker initial values to a valid fallback without altering saved dates, and guard mounted state. |
| Low/medium | Prompt controllers were not explicitly disposed, and list deletion closed the editor without waiting for the database result. | Route-owned controller lifetime; await list deletion, handle failure and prevent a duplicate request. |
| Medium | A JSON null/invalid daily-reset marker could block native reset initialization. | Validate markers as actual calendar days; initialize invalid/missing markers once. |
| Medium | A widget rendering exception could interrupt other instances or the reset schedule; a notification permission callback could propagate a native exception. | Isolate widget lifecycle/update and callback errors; keep independent refresh work running. |

## Verification
Added four Dart regressions (snapshot/scheduling interruption and retry; receipt pruning; queued reorder; late disposal) and three Android instrumentation regressions (null reset marker, unchanged/removed reminder, orphan posted notice). Existing suites are retained.

Locally executed: Python QA harness unit tests (19/19), Python compileall, shell syntax checks, Android XML parsing, and Google Play asset validator (44 checks). The hosted GitHub workflows must execute Flutter analysis/tests, native compilation and instrumentation, release-mode runtime, dependency/secret scanning, and background stress; see workflow results on the audit commit for actual outcomes. No physical device was connected.

## Remaining constraints
Android notification visibility, lock-screen taps, reboot/force-stop, inexact reminder timing, and OEM background/battery behavior require physical-device acceptance. True simultaneous power-loss/disk-full fault injection and long-session heap profiling remain unverified; local backups are best-effort, not a guarantee against all corruption. The journal and snapshots remain local and may grow with large data sets; no destructive truncation added. Prior QA APK is no longer the exact latest source; rebuild/test the current release artifact before the phone session. Store owner details (support email, brand name), production signing and Play Console review still require owner action. iOS production validation is outside this Android audit.
