# Google Play data safety — Android draft, verify against final AAB

This is a preparation worksheet, not an approved Play submission. Validate it against the actual release manifest and all shipped SDKs.

- Data collected: anticipated **No**, because task content and preferences stay on the device and the release requests no internet permission.
- Data shared with third parties: anticipated **No**. The device launcher and lock-screen notification system display data locally, at the user's direction. No third-party analytics, advertising or remote crash reporting are configured.
- Account creation: **No**. No sign-in, account deletion workflow or remote account data.
- Data deletion: tasks can be removed within the app; clear app storage or uninstall to remove all local task data, settings and local recovery data.
- Ads: **No** in the current release.
- App access: no sign-in required; notification permission and opting into the widget/card are optional.
- Privacy policy: draft in `PRIVACY_POLICY.md`; also available offline from Settings > Privacy policy. Add the legal developer/support contact, publish a public URL, and enter that URL in Play Console.
- Notification permission: used for local reminders and optional lock-screen task display. Boot completed: reschedule local reminders and restore the card. The AndroidX widget/scheduling dependency includes the normal WAKE_LOCK permission. No exact-alarm, foreground-service, overlay, accessibility, advertising-ID or network permissions expected.
- Complete the target audience and content rating questionnaires using the actual app, not assumptions in this worksheet.
- Revisit every declaration before adding accounts, sync, ads, diagnostics uploads or third-party SDKs.
