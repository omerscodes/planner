# Store asset validation and capture provenance

Validated 25 December 2026. The underlying application implementation is Planner 1.0.0+5, commit `6a6324fd5da97453e78bfd3b69fda5be73f16c56`. Subsequent screenshot-only tooling revisions do not change the installed app's functionality.

- **Real home, completed, and settings pixels:** [Android screen capture run 51839718970](https://github.com/omerscodes/planner/actions/runs/51839718970) used [CI APK run 51814991627](https://github.com/omerscodes/planner/actions/runs/51814991627). Those three captures succeeded and were visually checked; the run initially failed only to capture the task editor because an off-screen control had empty bounds.
- **Real task editor:** [corrected Android screen capture run 51840254200](https://github.com/omerscodes/planner/actions/runs/51840254200) used [CI APK run 51839718959](https://github.com/omerscodes/planner/actions/runs/51839718959) for the unchanged app with revised capture tooling. The editor was captured on Android at 1080×1920 and inspected; the keyboard, list chooser, priority/date/reminder controls and Add task button are visible.
- **Widget and secure lock-screen images:** [verified Android capture run 51814991574](https://github.com/omerscodes/planner/actions/runs/51814991574) used CI APK run 51814991627. The promotional images and feature graphic place genuine crops of the native UI on a neutral branded background, omitting system-only notices and unrelated launcher branding. The lock-screen image shows the collapsed notification and the expanded card, not a promise to bypass authentication. The underlying UI is unchanged.
- **Icon:** original Planner adaptive launcher artwork (`ic_launcher_foreground.xml` and `ic_launcher_background.xml`) rasterized as the square Play Store icon, in the existing violet and white palette. No store badges, rankings or pricing claims.

The four full in-app screenshots have zero differing pixels compared with their original emulator captures after RGB PNG conversion. The two promotional screenshot layouts are presentations of actual screenshot crops, not unmodified full-screen captures. The screenshot count, dimensions, PNG channel types, file-size limits, listing character counts, release notes and alt-text lengths are validated below. This is a technical/static check, not Google approval.

## Validation output

```text
a766ddc65af8ca22ec063fad6c39494518862d7f65a9c611e4e7ae10f110b992  graphics/app-icon-512.png
0b71feeb12a9af87247e8f558db37183dd50b5c3b3ffc2eff5e9e29f04cf24dc  graphics/feature-graphic-1024x500.png
35e0ae113bc8a612c988b056173c2d5e6921c95de6d780eff2ca55c551fb1aee  phone-screenshots/01-task-lists.png
ebb5f15315e1af0d012814938c75d961932840ebeb41e619c70d44dfdc5388f0  phone-screenshots/02-home-widget.png
d38c3e5b26ebb137dca943986594a48b3ee22da26e419ed97d6b8c6b06e67a2c  phone-screenshots/03-lock-screen.png
419af6e0466a10570892f9017f33e204726cfdc19a3df40241b0fdc4e0b4dd64  phone-screenshots/04-add-task.png
dcc1545c56bb6e56ab014efbfa48cf55586c91897d961a84a7204058203e5754  phone-screenshots/05-completed-tasks.png
079818a1cd5bf0c3fed2b3e9b50f9118954481d90a53b85a971b637ceda18c78  phone-screenshots/06-settings.png
app-name.txt: 24/30 characters
short-description.txt: 73/80 characters
full-description.txt: 1583/4000 characters
release-notes.txt: 318/500 characters
PASS: 44 static asset and metadata checks
```
