# Planner change history

This file summarizes the current unreleased Android candidate. The Git commit history and dated technical audit reports remain authoritative. No production release has been recorded.

## Unreleased — 1.0.0 RC1 (physical QA only, versionCode 5)

Source frozen at [4f48c38](https://github.com/omerscodes/planner/commit/4f48c38f182ef24b2e925a068efc873e77e8e1fb). See [candidate receipt](docs/releases/1.0.0-rc1-physical-qa.md).

### Application
- Offline task/list management, completion/restoration and customizable lists, text, theme and resets; Android home-screen widget and optional lock-screen notification card.
- Durability and background reliability: SQLite source of truth, redundant checkpoints, native action journal/receipts, repeat-action reconciliation, reminder repair and boot refresh. [Edge-case recovery](docs/ANDROID_EDGE_CASE_RECOVERY.md).
- Data protection: private surfaces, masked task titles, restricted native receivers and removal of stale notices, backup exclusions and diagnostics without task contents. [Security audit](docs/ANDROID_SECURITY_AUDIT.md).
- First use, accessibility and usability: optional permission flow, manufacturer-specific setup guidance, labeled controls, large-font checks and clear validation. [Setup](docs/ANDROID_FIRST_USE_SETUP.md), [usability](docs/ANDROID_USABILITY_AUDIT.md).
- Performance and packaging: retained appearance, measured checkpoint optimization, runtime and package-size audits, reviewed dependency inventory and notices.
- Update/migration: explicit schema/format guards, backward-compatible legacy records and recovery, transaction rollback tests, preserved task identities, metadata, native journal actions and older pending reminders. Database version remains 4. [Migration audit](docs/ANDROID_UPDATE_MIGRATION_AUDIT.md).

### Release engineering
- Pinned Flutter and committed dependency lock, reviewed runtime Maven graph, same-source CI, Android 4 KB/16 KB verification, security/license checks and production signing isolation. [Production pipeline](docs/GOOGLE_PLAY_PRODUCTION_PIPELINE.md).
- No Google Play submission, production signing, physical-phone acceptance or actual Play-signed higher-version upgrade yet. Historical evidence for older builds remains in the dated reports, not claimed as the exact RC1 test results.
- Repository organization: preserved original branches/commits, froze the exact tested source as RC1, recorded exact artifact checksums and a recovery strategy. Documentation-only follow-up does not change RC1 app bytes.

For future updates, append a new dated section with versionCode, tested SHA, artifact/evidence links, user-visible and migration changes, and current acceptance status. Do not edit old receipt hashes or erase prior release/incident history.
