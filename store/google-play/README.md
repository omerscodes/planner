# Planner Android – Google Play material pack

Prepared for the 1.0.0 launch candidate, English (United States). All content must be approved against the final owner-signed Android build.

## Upload these in Main store listing

| Field | File |
|---|---|
| App name | [app-name.txt](app-name.txt) |
| Short description | [short-description.txt](short-description.txt) |
| Full description | [full-description.txt](full-description.txt) |
| App icon (512 × 512 RGBA PNG) | [app-icon-512.png](graphics/app-icon-512.png) |
| Feature graphic (1024 × 500 RGB PNG) | [feature-graphic-1024x500.png](graphics/feature-graphic-1024x500.png) |
| Phone images, numbered in upload order | [phone-screenshots/](phone-screenshots/) |
| Image descriptions / provenance | [SCREENSHOTS_AND_ALT_TEXT.md](SCREENSHOTS_AND_ALT_TEXT.md) |

## Submission documents

- [Listing field summary](../LISTING.md)
- [Data safety and App content worksheet](../DATA_SAFETY_DRAFT.md)
- [Markdown privacy policy draft](../PRIVACY_POLICY.md)
- [Hostable privacy-policy HTML draft](privacy-policy.html)
- [First release notes](release-notes.txt)
- [App review instructions](reviewer-instructions.txt)
- [Play Console step-by-step checklist](PLAY_CONSOLE_CHECKLIST.md)
- [Automated asset validation](ASSET_VALIDATION.md)
- [Physical-device QA](../../docs/android-device-test.md)
- [Release signing guidance](../../docs/GOOGLE_PLAY_RELEASE.md)

## Owner inputs still required

1. Approved public developer name and public support email.
2. Approved app display name, package identity, launch pricing, intended audience and distribution markets; verify ownership and trademark/asset permissions in the [IP audit](../../docs/ANDROID_DEPENDENCY_IP_AUDIT.md).
3. Accessible, reviewed public privacy-policy URL with no draft placeholders and matching in-app legal contact.
4. Verified Play Console account, physical-device acceptance, production signing, final declarations and applicable testing/approval.

No store listing has been submitted or published. The material pack is independent of the test-signed APK or AAB; **never upload QA-signed builds to Play.** See the signing instructions.

To run the asset checks: `python3 store/google-play/validate_assets.py` from the repository root. The validator checks file dimensions, bit depth, PNG type, sizes, text limits, image count, and records checksums, not Google's subjective policy review.
