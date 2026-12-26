# Google Play Data safety and App content — Android worksheet

Reviewed 27 December 2026 against the audited Android 1.0.0 (versionCode 5) QA release from tested application commit `4f9435710325e2824f5798efa96c3dda4d882f38` (APK SHA-256 `cd2ff4d5e8c8d00e74d44a294b1a1f6843e84749a139fa965aa18077e4836229`). This is a proposed response sheet, not a completed or approved Play declaration. Re-check the actual owner-signed AAB and every active track before submitting.

## Data safety

| Question | Proposed response / evidence |
|---|---|
| Does the app collect any required user data types? | **Proposed No**, for off-device collection by this build, including SDKs: tasks/preferences processed locally; audited release has no INTERNET permission. Final owner-signed AAB, every active track and actual app/SDK behavior must be rechecked. |
| Sharing with third parties | **Proposed No, conditional on the user-initiated transfer exception.** Planner passes local task content to Android notification and launcher/widget hosts for features the user explicitly enables (places a widget, chooses the card, sets a reminder). No known external service receives it from Planner. Google includes direct on-device transfers to another app in sharing unless an applicable exception covers them. Verify that each external-surface transfer is reasonably expected as part of the user action, or use the applicable disclosure/consent and declaration. Third-party launchers/notification readers may see local display content under device permissions. If the exception cannot be supported, declare the applicable user-content sharing truthfully; do not use absence of INTERNET alone to answer No. |
| Data types | No off-device collection identified for current release. Local task/list/tag/title/reminder content and preferences may constitute user-generated content. If a nonexempt transfer is established, map actual content to the live form categories (including other user-generated content where applicable), purpose app functionality and optionality if supported by feature flow. Do not guess or certify categorization before review. No identified off-device location, contacts, messages, device identifiers, ads or crash analytics from Planner. |
| Encryption in transit | No app data is transmitted. Do not claim an encryption-in-transit badge if the form does not apply. Do not claim end-to-end encryption or app-level encryption at rest. |
| Account creation | None. No login or user account. |
| Account deletion | Not applicable; the app has no accounts or remote account data. |
| Local deletion | Delete tasks within Planner. Clearing app storage or uninstalling removes local task data, settings and recovery copies; no cloud copy. Local recovery data may retain earlier versions until rotation/clear, so deletion of one task is not secure erasure of every prior copy. |
| Privacy policy | `PRIVACY_POLICY.md` and hostable `google-play/privacy-policy.html` are draft templates. Add the verified developer identity and contact, agree support-message handling, publish a public non-geofenced read-only HTTPS HTML URL with no login, and put the same contact in `lib/legal.dart` and `LISTING.md`. The offline preflight checks structural consistency only. |
| Ads | **No** in this Android release. |
| Purchases | No billing or subscription implementation in this build. Store pricing is a separate owner decision. |

## Android permissions

Release manifest audit allowed only:
- `android.permission.POST_NOTIFICATIONS`: optional user permission on Android 13+ to show local reminders and the lock-screen card.
- `android.permission.RECEIVE_BOOT_COMPLETED`: restore future reminders and enabled card after device restart.
- `com.planner.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`: app-specific receiver protection; not a user-data permission.

No Internet/network-state, advertising ID, WAKE_LOCK, precise alarm, overlay, accessibility-service, storage, location, camera, microphone or contacts permissions were present in the audited release. The app uses Android's native widget/notification APIs. Verify the final merged manifest, not just source code. Notification delivery is best-effort, not exact alarm delivery.

## App content declarations

- **App access:** all functionality accessible without login. Use `google-play/reviewer-instructions.txt` for widget and card setup if useful.
- **Ads:** no.
- **Content rating (IARC):** complete the live questionnaire honestly. Current app is a private productivity utility; no public UGC feed, messaging, social interaction, gambling, violence, adult content, purchases or web browser. Users can type arbitrary private task text; it is not published to others. Do not choose a rating manually or treat this as an IARC certificate.
- **Target audience:** owner must select intended ages. This is a general productivity app, not designed or marketed specifically for children. Review Families policy if choosing child age groups; do not confuse intended audience with the content rating.
- **Health apps and Financial features:** both forms are required for closed/open/production tracks even if the app has no such functionality. Proposed responses are no health features/health-data access for a health feature and no financial features, subject to owner confirmation and final bundle. A generic private task typed by a user is not a dedicated health or financial feature. Complete the live forms.
- **Government, news, gambling, other sensitive access and other applicable App content forms:** current Planner does not provide those services; answer the exact live questions truthfully. Review regional requirements and device catalog.
- **Permissions declaration:** no restricted/high-risk Android permission expected from the current manifest. If Play flags one, investigate the final bundle rather than dismissing it.
- **Developer verification, trader status, store support details and availability:** owner-only; complete according to actual identity and business status.

## Evidence and official guidance

- [QA release build, manifest audit, security dependencies and 4 KB/16 KB runtime checks](https://github.com/omerscodes/planner/actions/runs/52006758955)
- [Current release permission allowlist](https://github.com/omerscodes/planner/blob/4f9435710325e2824f5798efa96c3dda4d882f38/tool/android_release_audit.py)
- [Data safety requirements](https://support.google.com/googleplay/android-developer/answer/10787469)
- [User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311)
- [Health declaration](https://support.google.com/googleplay/android-developer/answer/14738291)
- [Financial features declaration](https://support.google.com/googleplay/android-developer/answer/13849271)
- [Prepare for review and privacy policy](https://support.google.com/googleplay/android-developer/answer/9859455)

Revisit before introducing analytics, cloud sync, sharing, ads, accounts, purchases, crash-report uploads, a network permission, or any third-party SDK. Releasing a new bundle or maintaining other tracks can change the declarations.
