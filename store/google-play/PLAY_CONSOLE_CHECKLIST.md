# Planner – Google Play Console submission checklist

Reviewed 27 December 2026. This is an owner-guided submission plan, not a claim of store approval.

## A. Prepare the account and final identity

- [ ] Open [Google Play Console](https://play.google.com/console/) on a browser and sign in as the verified account owner.
- [ ] Create/verify the developer account if needed. Complete identity, contact, registration and applicable trader/organization disclosures. Google requires the global trader-status declaration for new accounts and existing active accounts by 1 February 2027; the owner must choose the accurate status. For a new personal account, complete any Android device verification task using the Play Console Android app on a real phone.
- [ ] Approve a public developer name and working support email. Use them consistently in the listing (Developer name and Support email rows), both privacy policy drafts and in-app legal notice. Do not put credentials, passwords, ID documents or keystore secrets in chat or Git.
- [ ] Confirm title and package identity. Proposed title: **Planner: Tasks & Widgets**. Current package ID: `com.planner.app`. Before installing a disposable-key QA APK on a certified physical device, check the package status in Play Console and complete its registration for your app. Google may require proof of a previously used signing key if a package has already been observed on certified Android devices. Our QA signing keys were deliberately discarded; do not assume those keys can prove ownership. If registration is blocked, follow the official ownership/request process; changing the ID requires explicit owner approval and a new compatibility assessment. Do a name/trademark review; the title proposal is not legal clearance.
- [ ] Complete owner/legal IP review in [Android dependency and IP audit](../../docs/ANDROID_DEPENDENCY_IP_AUDIT.md): copyright holder, source/design rights, name/logo/package clearance, and marketing typography/system imagery provenance. Check the new release license gate and Play SDK warnings.
- [ ] Confirm launch pricing (proposed: free). Play does not allow an app that was already offered free to be switched to paid download; do not make this permanent decision without owner approval. Future billing would require separate development and policy review.

## B. Create the Play Console app and fill the listing

1. After the package-status check above, use **Create app** and register the package as directed by the Console. Set default language English (United States), App (not Game), display name from `app-name.txt` and the approved pricing decision.
2. Under **Grow users → Store presence → Main store listing**, paste the content of `app-name.txt`, `short-description.txt` and `full-description.txt`. The maximum lengths are 30, 80 and 4,000 characters respectively.
3. In Graphics upload `graphics/app-icon-512.png` and `graphics/feature-graphic-1024x500.png`. Upload the six files in `phone-screenshots/` in numbered order. Add the suggested alternative text where the current Console offers it.
4. Select **Productivity** and appropriate available tags. Enter your public support email (required), plus website/phone only if accurate.
5. Review the store preview on a phone-sized display for missing/incorrect screenshots and text. Do not upload test screenshots with emulator diagnostics, other notifications, branding overlays unrelated to Planner or QA logs. Do not add app claims that differ from the actual release.
6. Optional video and dedicated tablet/foldable imagery are not part of this phone-first package. Only provide those after real capture and device testing. Review any device-type requirements/warnings shown for the app.

## C. Privacy, declarations and content rating

- [ ] Replace owner placeholders in `../PRIVACY_POLICY.md`, `privacy-policy.html` and `lib/legal.dart`; confirm the policy accurately describes support-message retention and actual developer identity. Publish the HTML as a stable public, non-geofenced, no-login, non-PDF page. Check the URL in a signed-out browser, across target markets as feasible, and enter the actual stable HTTPS URL as plain text in the Privacy-policy URL row of LISTING.md and in Play Console. Remove all draft markers, approve support-message handling, and run `python3 store/google-play/play_publication_preflight.py`. This local structural pass is not proof the site is live, or legal review. Keep the in-app privacy notice consistent.
- [ ] **Monitor and improve → Policy and programs → App content**: complete the Data safety form from `../DATA_SAFETY_DRAFT.md` after final AAB review. Do not claim cloud sync, end-to-end encryption or remote deletion. Recheck local widget/notification handoffs against the user-initiated transfer exception; no INTERNET permission alone does not prove no sharing.
- [ ] App access: no login; reviewer instructions provided in `reviewer-instructions.txt`.
- [ ] Complete Health apps and Financial features declarations, including if neither feature is offered. Confirm live forms and all other applicable declarations.
- [ ] Ads: no in current build. Complete content rating and target-audience questionnaires truthfully, based on actual product and intended ages. Complete any additional live declarations applicable to your account and target markets.
- [ ] Confirm country/region availability, price and distribution decisions.
- [ ] Review Google’s required policies and request corrections if the Console flags any issue. Approval is not guaranteed by this checklist.

## D. Generate the real upload AAB

- [ ] Finish actual-phone QA in `../../docs/android-device-test.md`, including TalkBack/Switch Access, secure lock-screen actions, widget, privacy, reminder timing, reboot and battery reliability.
- [ ] Verify final source and dependencies, green Android CI, release audit and runtime (including 16 KB devices). Latest exact QA release campaign passed all 12 expanded compatibility profiles and both standalone release runs. Do not substitute that evidence for Play-distributed/physical tests or new runtime source changes.
- [ ] Confirm app ID, versionName `1.0.0`, versionCode `5` (or bump if that code is already used), minSdk 26 (Android 8), targetSdk 36 (Android 16). Google Play requires API 36 for ordinary new apps at the time of this preparation, and supports 16 KB devices; audit the final bundle.
- [ ] Approve private release-repository visibility (the present repository is public; the production job will refuse to sign there). Keep any signed candidates private until expired or removed. Configure the protected `google-play-upload` GitHub environment with the private upload keystore and fingerprint, approved source SHA and confirmed highest used versionCode per [production pipeline runbook](../../docs/GOOGLE_PLAY_PRODUCTION_PIPELINE.md). Store credentials securely; do not send them in chat.
- [ ] Run the **Android release readiness** Play-upload mode on the approved default branch, type PREPARE PLAY AAB and enter the intended versionCode. Same-run build, runtime, security and dry-run promotion must pass before isolated owner signing. Use **only** the owner-signed `Planner-Play-Upload.aab` together with its checksums and audit. The automatically generated QA bundle or debug APK marked **DO NOT UPLOAD** is not a production submission. Do not upload or test with a different signer over a personal install without preserving data.

## E. Test through Google Play

1. Go to **Test and release → Internal testing**. Create a release with the real AAB, enable Play App Signing if requested, and paste `release-notes.txt`. Add trusted testers and install from the Play opt-in link.
2. Review the device catalog, bundle warnings, policy warnings and automated pre-launch report. Re-test the actual Play-distributed APK on a real Android phone.
3. If the developer account is personal and created after 13 November 2023, Google requires a closed test with at least **12 continuously opted-in testers for 14 days** before applying for production access. Keep tester feedback, recorded changes and test participation; satisfy the live account-specific Console requirements.
4. When all gates and any production-access approval are complete, create the production release, verify listing and rollout settings, and submit for Google review. Publication is a separate owner decision.
5. After launch, monitor Android vitals, reviews, crash/ANR reports and policy notifications; preserve the upload key and increment versionCode for every update.

## Official guidance (reviewed 27 December 2026)

- [Android developer verification: registering Play package names](https://support.google.com/googleplay/android-developer/answer/16984799)
- [Google’s guide to developer verification, including new apps](https://developer.android.com/developer-verification/guides/pdf-guides/pdc-guide.pdf)
- [Global trader status](https://support.google.com/googleplay/android-developer/answer/17594752)

- [Create and set up your app, metadata and support contacts](https://support.google.com/googleplay/android-developer/answer/9859152)
- [Preview assets and image specifications](https://support.google.com/googleplay/android-developer/answer/9866151)
- [Prepare app for review](https://support.google.com/googleplay/android-developer/answer/9859455)
- [Data safety](https://support.google.com/googleplay/android-developer/answer/10787469)
- [Target API requirement](https://support.google.com/googleplay/android-developer/answer/11926878)
- [16 KB page sizes](https://developer.android.com/guide/practices/page-sizes)
- [Price choices](https://support.google.com/googleplay/android-developer/answer/6334373)
- [Device verification](https://support.google.com/googleplay/android-developer/answer/14316361)
- [Personal account testing requirement](https://support.google.com/googleplay/android-developer/answer/14151465)
- [User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311)
- [Health apps declaration](https://support.google.com/googleplay/android-developer/answer/14738291)
- [Financial features declaration](https://support.google.com/googleplay/android-developer/answer/13849271)
- [Release notes and release rollout](https://support.google.com/googleplay/android-developer/answer/9859348)
