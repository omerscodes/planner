# Planner Android continuous integration and maintenance
Updated 2026-12-27. Proposed on the maintenance branch, not a change to the frozen RC1 APK.

## Automatic checks

| Event / change | Checks |
| --- | --- |
| Pull request opened, synchronized or reopened (including drafts); push to main | All three scope jobs always run. Application, Android, database, Flutter, test, dependency, security, store and CI changes use the Android pipelines. |
| Documentation-only diff (specific root Markdown files, docs Markdown, release receipt JSON) | Cheap scope and aggregate gates; no Flutter/Gradle build, Android emulator, or Swift runner. Store files, license notices, dependency inventory JSON, manifests and unknown paths do not qualify. |
| Only iOS shared source / Swift decoding check | Foundation-only Swift contract check on Ubuntu 24.04; Android build/stress/release skipped. Changes to CI itself also exercise Swift. Unknown or unresolvable history is conservative; missing/empty diff runs Android and Swift. |
| Manual CI / release QA / stress dispatch | Full corresponding campaign, on the checked-out source. Manual CI also checks Swift. |
| Weekly dependency watch (Monday 06:37 UTC) | Exact reviewed hosted Pub and resolved release-runtime Maven coordinates, OSV querybatch; no Flutter, Gradle or emulator. Also manually runnable; scanner changes exercise it in PRs. GitHub only schedules the workflow after it exists on the default branch. |
| Explicit expanded compatibility campaign, capture, UI diagnostic, Play promotion synthetic tests | On demand. No duplicate auto-capture/UI workflow or old campaign-marker polling. License evidence is collected by the release gate. |

Feature branches should have an open PR for automatic checks. Direct pushes to main are also checked. Use an ordinary `pull_request` event (not `pull_request_target`), repository read-only defaults, checkout with credentials not persisted, and pinned actions. PR runs check out the merge commit. Cross-run reuse deliberately excludes PR artifacts, whose API head SHA may differ from the checkout. Only superseded PR runs are cancelled; manual QA and production-preparation runs retain unique concurrency groups. No admin settings, environment approvals, or private credentials are configured by this change.

## Three stable required checks

After reviewing and merging the maintenance PR and release preparation into main, repository owner should configure branch rules that require PR review, an up-to-date branch, and these three exact job checks from GitHub Actions:

- `ci-gate`: Flutter/Dart and SQLite tests, SDK/lock checks, API 34 native and UI accessibility/usability, API 30/35/36 native/launch, real launcher widget and secure PIN keyguard, old-to-new debug update, Swift Foundation serialization/privacy contract on Linux when applicable (not an iOS SDK or widget integration test).
- `release-gate`: QA-signed release APK/AAB, strict merged manifest identity and permission policy, packaged license notices and Maven graph, 4 KB/16 KB exact APK runtime, live OSV and source/history secret scan, same-run Play promotion dry run. Production upload remains manual, private-repository-only, default-branch-only, owner-approved and gated.
- `stress-gate`: separate QA fixture build and SQLite fault-injection tests, real reboot/Doze/background action and synchronization stress on API 30/35 (16 KB)/36.

Gates must be successful; an applicable failed/cancelled/skipped job fails the gate. Non-applicable jobs are explicitly skipped, not reported as tests passed. Scope failure is never treated as docs-only. GitHub merge conflicts prevent PR workflow execution; resolve conflicts and rerun before merging. Do not require individual matrix jobs on docs-only PRs. Do not waive checks because a second attempt passed. Review any infrastructure error and retain both attempts; rerun only after determining whether the error is environmental. Test floors (143 visible Flutter cases, 34 native cases) are intentional regression tripwires; legitimate removals or restructuring require explicit review and test evidence. Gradle download retry remains restricted to recognized infrastructure failures, with bounded exponential backoff and jitter. Persistent upstream errors are still red. All three active Android build paths avoid resolving the discarded template's Pub dependencies; the authoritative lockfile is enforced after bootstrapping. Cache keys share the reviewed SDK/dependency graph across debug, release and stress builds subject to GitHub's branch/cache restrictions.

## Evidence and update testing

- Flutter tests emit the Dart test JSON protocol to a raw artifact; validate the terminal successful result, complete start/done pairs, no skipped/failed visible tests, and minimum reviewed test count. The time-zone tests remain separate and are not removed.
- Native API 34 uses actual JUnit reports, checks the annotated Kotlin source count and requires unique fully completed cases, no skips/failures/errors. Other native API runs must match the annotated test count and minimum reviewed suite size.
- Pin Flutter/Dart/engine revisions to the reviewed inventory; enforce the lockfile and compare its bytes against the checkout. The release gate still checks the actual resolved Maven graph/licensing; any SDK/dependency upgrade requires review.
- Debug upgrade baseline must come from a completed CI push/manual run, from an earlier ancestor SHA, with a successful `flutter` job and an available debug APK artifact. Search all pages of matching artifacts across branches; the latest eligible ancestor is preferred; a known RC1 run is tried only after validating the same prerequisites. No eligible baseline now fails; there is no successful no-op. Supply an eligible run ID in manual CI if needed. Retain known-good debug baseline artifacts before expiry; run CI on the previous trusted source to rebuild if necessary. A passing producer does not imply all jobs in its historical run passed.
- Diagnostic capture and UI jobs take an explicit completed CI run ID of exactly the selected dispatch SHA. Expanded compatibility uses completed push/manual build runs with ancestry and narrow source-diff validation. Run expanded compatibility across minimum/API intermediate versions before a release, using the verified candidate's matching artifacts. Stress reuse is opt-in, hashes checked, ancestry/source checked; standard PR and main flows build fresh.
- Weekly review compares the inventory's recorded lock SHA and exact hosted package coordinates before querying OSV. It does not resolve Gradle or scan a newly built APK. The release job still scans actual resolved coordinates. Newly reported advisories or unavailable/incomplete queries fail the scan; no-known-matches is not proof of zero vulnerabilities. SDK, Gradle plugins, build-time tooling, OS patches and legal/ownership issues still deserve separate periodic review.

## Before each production candidate

1. Check PR gates and linked raw evidence; compare prior attempts for flakes. Do not merge if any required check is missing, failed, cancelled, or an unexplained rerun was needed.
2. Run the expanded compatibility campaign against matching source/artifacts, including the minimum API; perform the physical device checklist (especially secure keyguard, real manufacturer restrictions, long background/overnight reliability, TalkBack).
3. Preserve a verified debug upgrade baseline and QA artifact checksum/commit/run evidence before retention expires. Test changes against previously installed data (debug upgrades are not production Play-signed upgrades).
4. Review dependencies/advisories, permissions, Google Play requirements, Data Safety and privacy/contact information. Keep production signing isolated; no automatic publication. Review the protected production pipeline documentation and release receipts.
5. A known-good older app binary must not be substituted as a new release. Fix forward with a higher version code and compatible data migration if needed.

No application source, appearance, dependency versions, signed release candidate or user data was modified by this maintenance change.

## Recent incident prevention (27 December)

- The shared Swift check is unchanged; compile and execute it with the Swift compiler preinstalled on the explicit Ubuntu 24.04 runner image. Log its compiler version. A failed/cancelled/unavailable applicable check still fails the aggregate gate. Native iOS/Xcode integration remains separately unverified.
- Before release APK installation, confirm Android boot completion, package service response and three healthy samples of one system_server PID. Retain pre-install crash evidence and failed command output. A persistent service failure is a failed infrastructure test, not an application pass; do not retry application assertions.
- See [recent failure review](CI_FAILURE_REVIEW_2026-12-27.md) for incident IDs, evidence and follow-up.
