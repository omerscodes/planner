# Store asset validation and capture provenance

Revalidated 27 December 2026. The four in-app captures now use Planner 1.0.0+5 tested commit `4f9435710325e2824f5798efa96c3dda4d882f38`. The two existing system integration composites and feature graphic retain the earlier verified capture provenance below; they remain drafts until ownership and physical-device compatibility review.

- **Current real home, add-task, completed and settings:** [latest Android capture run 52006759047 / artifact 17935267329](https://github.com/omerscodes/planner/actions/runs/52006759047/artifacts/17935267329) used CI APK run 52006758958 at exact tested source. The four actual 1080×1920 captures were converted to RGB PNG only. ImageMagick pixel comparison reported 0 differing pixels in each. Settings now shows actual optional setup and notification denial status; home has actual widget/Settings icons. No interface enhancement.
- **Widget and secure lock-screen images:** [verified Android capture run 51814991574](https://github.com/omerscodes/planner/actions/runs/51814991574) used CI APK run 51814991627. The promotional images and feature graphic place genuine crops of the native UI on a neutral branded background, omitting system-only notices and unrelated launcher branding. The lock-screen image shows the collapsed notification and the expanded card, not a promise to bypass authentication. The underlying UI is unchanged.
- **Icon:** original Planner adaptive launcher artwork (`ic_launcher_foreground.xml` and `ic_launcher_background.xml`) rasterized as the square Play Store icon, in the existing violet and white palette. No store badges, rankings or pricing claims.

The four full in-app screenshots have zero differing pixels compared with their current original emulator captures after RGB PNG conversion. The two promotional screenshot layouts are presentations of actual screenshot crops, not unmodified full-screen captures. The screenshot count, dimensions, PNG channel types, file-size limits, listing character counts, release notes and alt-text lengths are validated below. This is a technical/static check, not Google approval.

## Validation output

```text
a766ddc65af8ca22ec063fad6c39494518862d7f65a9c611e4e7ae10f110b992  graphics/app-icon-512.png
0b71feeb12a9af87247e8f558db37183dd50b5c3b3ffc2eff5e9e29f04cf24dc  graphics/feature-graphic-1024x500.png
73ca67707755b8ebb615224e9942aced4593df5d6f31b3f536eaa7ed0f2c387f  phone-screenshots/01-task-lists.png
ebb5f15315e1af0d012814938c75d961932840ebeb41e619c70d44dfdc5388f0  phone-screenshots/02-home-widget.png
d38c3e5b26ebb137dca943986594a48b3ee22da26e419ed97d6b8c6b06e67a2c  phone-screenshots/03-lock-screen.png
80fa17ddd24a4bd190dca03f32620215fc6a30b96a55e4c7c0be55ba51c5d3a9  phone-screenshots/04-add-task.png
932874d791a4a3c123c14bb90b9b22a9722e74c223ec36bf783a780554a8ddee  phone-screenshots/05-completed-tasks.png
8ec20862446e4ff768dbf6f702f810a3714069ad3a66f4d09d56fc88d273cfbe  phone-screenshots/06-settings.png
app-name.txt: 24/30 characters
short-description.txt: 72/80 characters
full-description.txt: 1583/4000 characters
release-notes.txt: 318/500 characters
PASS: 44 static asset and metadata checks
```

Owner must confirm app branding, the reused promotional font license and incidental system/wallpaper/keyboard rights or replace those assets. Screenshot authentic capture does not establish distribution rights.
