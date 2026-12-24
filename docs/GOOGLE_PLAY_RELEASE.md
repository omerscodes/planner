# Android release readiness — Phase 4B

## Identity and technical gates
- Application ID: `com.planner.app` (retained for upgrade compatibility; confirm Play Console availability).
- Version: `1.0.0+5` (versionCode 5). Bump the code for every new Play upload.
- Android 8+ (minSdk 26); target/compile at least API 36. Release audit checks the merged bundle manifest, not just source configuration.
- Flutter SDK pinned to the version used by the preceding compatibility run. Check in the lockfile produced by the same release CI run; subsequent jobs enforce it.
- The release manifest removes network, network-state and advertising ID permissions. Unexpected permissions or exported components fail the audit. No cloud backup/transfer; local recovery only.
- QA automatically builds a release-mode AAB, checks its signer and bundle structure, verifies native 64-bit ELF alignment and 16 KB bundle packaging, and builds a bundle-derived universal APK. Tests run on genuine 4 KB and 16 KB emulator images and check completion persistence. These are gates, not an assertion that a particular run has passed.
- The QA signing key is disposable and never retained. Never upload the QA bundle to Play. A freshly generated QA build cannot upgrade a previous QA build signed with a different key without uninstalling (which deletes its local data).
- Direct release builds require explicit signing credentials; the Flutter debug signing fallback is removed.

## Owner-only preparation (no credentials in chat or repository)
1. Confirm the package ID is available in your Play Console and register the app as Android. Verify developer identity and any required device verification. Decide whether to use an existing upload key (for an existing app, do not create a different key without following the Play key reset procedure).
2. For a new app create a dedicated upload key in a directory outside Git. Example (password prompted; retain a secure offline backup):
   `keytool -genkeypair -v -keystore planner-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias planner-upload`
   Use `keytool -list -v -keystore planner-upload.jks -alias planner-upload` to obtain the SHA-256 certificate fingerprint.
3. Protect the default branch; set up a GitHub environment **google-play-upload** restricted to the default branch. Use required reviewers where available. Store the base64-encoded keystore and passwords as environment secrets: `PLAY_UPLOAD_KEYSTORE_B64`, `PLAY_UPLOAD_STORE_PASSWORD`, `PLAY_UPLOAD_KEY_ALIAS`, `PLAY_UPLOAD_KEY_PASSWORD`. In the same environment set variable `PLAY_UPLOAD_CERT_SHA256` to the upload certificate fingerprint. Base64 is not encryption; keep the encoded file private and delete temporary copies. Never commit or share credentials.
4. Require green Android CI, release build/runtime checks, reviewed dependencies/lockfile, and actual-device QA before merging or signing. Manually run **Android release readiness** on the default branch selecting **play-upload**. Only this manual run may access the protected environment and sign the output. Download **planner-play-upload-bundle** and verify its SHA-256 file and audit report. The workflow does not publish anything.
5. In Play Console use Play App Signing and upload **Planner-Play-Upload.aab** to the internal test track. Play's app signing key is distinct from the upload key. The Play-installed app generally cannot update a debug/QA installation with a different signer; do not uninstall a device with valued local data to test without warning.
6. Check Play Console's bundle/library and policy warnings and pre-launch reports; install the Play-delivered build. Finish physical-device regression and the required account-specific testing track before applying for production.

## Submission and progress checklist

### Implemented in repository
- [x] Native task actions, widget synchronization, lock-screen privacy controls, reminders, restart/time-zone handling and local database recovery.
- [x] Compatibility and in-place update regression workflows.
- [x] Release signing and separate disposable QA build pipeline.
- [x] Explicit release permission, exported-component, API and ABI/16 KB audit gates.
- [x] Release-mode emulator runtime checks.
- [x] Android-specific privacy policy and listing drafts.

### Must be verified, not assumed
- [ ] Release readiness job passes, including bundle signatures, manifest, 64-bit alignment, bundle-derived APK, 4 KB/16 KB runtime.
- [ ] Commit and re-verify the generated dependency lockfile.
- [ ] Confirm third-party dependency notices and final release artifact contents.
- [ ] Actual Android phone: secure lock screen, Samsung/Pixel notification behavior, widget actions and app synchronization, reboot, battery saver/Doze, offline use, timezone/daily reset, permission denial, data recovery and upgrade.
- [ ] Play Console pre-launch report and real Play-distributed installation.

### Owner and publication steps
- [ ] Verify Google Play developer account and package identity; choose final display name and support contact.
- [ ] Configure protected upload-key environment and Play App Signing.
- [ ] Review and finish privacy policy (publish stable public URL), data safety, target audience, ads declaration, app access, content rating, store assets and accessibility.
- [ ] Upload owner-signed bundle to internal testing; resolve Play warnings.
- [ ] Complete applicable closed-testing and production-access requirements.
- [ ] Approve and submit production release. Monitor Android vitals and feedback.
