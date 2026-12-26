# Google Play Data safety and App content — Android worksheet

Reviewed 25 December 2026 against the audited Android 1.0.0 (versionCode 5) QA release from application commit `6a6324fd5da97453e78bfd3b69fda5be73f16c56`. This is a proposed response sheet, not a completed or approved Play declaration. Re-check the actual owner-signed AAB and every active track before submitting.

## Data safety

| Question | Proposed response / evidence |
|---|---|
| Does your app collect or share any required user data types? | **No**, on current Android implementation: task content and preferences are processed/stored locally, no off-device transmission; the audited release has no INTERNET permission. |
| Data shared with third parties | **No** by the app. Launcher/widget and notification UI show local information at the user's direction, not to an external service. Third-party device services may access what is displayed under the user's own Android permissions. |
| Data types | None collected by the current Android release. Tasks, tags, lists, reminder times and local settings are device-only. No location, contacts, messages, device identifiers, advertising or crash analytics sent off-device by Planner. |
| Encryption in transit | No app data is transmitted. Do not claim an encryption-in-transit badge if the form does not apply. Do not claim end-to-end encryption or app-level encryption at rest. |
| Account creation | None. No login or user account. |
| Account deletion | Not applicable; the app has no accounts or remote account data. |
| Local deletion | Delete tasks within Planner. Clearing app storage or uninstalling removes local task data, settings and recovery copies; no cloud copy. Local recovery data may retain earlier versions until rotation/clear, so deletion of one task is not secure erasure of every prior copy. |
| Privacy policy | `PRIVACY_POLICY.md` and hostable `google-play/privacy-policy.html` are draft templates. Add the verified developer identity and contact, publish a public non-geofenced HTML URL with no login, and put the same contact in `lib/legal.dart`. |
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
- **Health, financial, government, news, loan, gambling or sensitive access declarations:** current planner does not provide those regulated services; respond to the exact questions shown by the Console. A generic task typed by a user is not a regulated app service.
- **Permissions declaration:** no restricted/high-risk Android permission expected from the current manifest. If Play flags one, investigate the final bundle rather than dismissing it.
- **Developer verification, trader status, store support details and availability:** owner-only; complete according to actual identity and business status.

## Evidence and official guidance

- [QA release build, manifest audit, security dependencies and 4 KB/16 KB runtime checks](https://github.com/omerscodes/planner/actions/runs/51814991575)
- [Current release permission allowlist](https://github.com/omerscodes/planner/blob/6a6324fd5da97453e78bfd3b69fda5be73f16c56/tool/android_release_audit.py)
- [Data safety requirements](https://support.google.com/googleplay/android-developer/answer/10787469)
- [Prepare for review and privacy policy](https://support.google.com/googleplay/android-developer/answer/9859455)

Revisit before introducing analytics, cloud sync, sharing, ads, accounts, purchases, crash-report uploads, a network permission, or any third-party SDK. Releasing a new bundle or maintaining other tracks can change the declarations.
