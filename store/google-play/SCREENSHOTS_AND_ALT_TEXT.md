# Phone screenshots – suggested order and alt text

All six upload images are 1080 × 1920 portrait, 8-bit RGB PNG (no alpha). The four full in-app pictures are latest verified Android emulator captures from run 52006759047 (tested application source 4f9435710325e2824f5798efa96c3dda4d882f38), converted only to required RGB PNG. The widget and lock-screen composites use the earlier verified capture run and their unchanged system integration layouts. The widget and lock-screen marketing images contain crops of real Android launcher and secure-lock-screen captures from the same app implementation, with text outside the UI; no fake controls or reconstructed app screens. They intentionally omit unrelated Android system alerts, unrelated launcher app icons and carrier branding. Uncropped captures are retained in the linked GitHub Actions evidence.

| Order | File | Suggested alternative text (≤140 characters) |
|---:|---|---|
| 1 | `01-task-lists.png` | Planner's Important Tasks, Daily Tasks and Tasks lists with completion controls, dates and a button to add a task. |
| 2 | `02-home-widget.png` | Planner home-screen widget with task checkboxes and pagination controls. |
| 3 | `03-lock-screen.png` | Collapsed and expanded Planner Android lock-screen notification showing progress and task actions. |
| 4 | `04-add-task.png` | Task editor for a title, optional tag, list, priority, due date and reminder. |
| 5 | `05-completed-tasks.png` | Completed Tasks panel showing a completed task that can be restored or deleted. |
| 6 | `06-settings.png` | Settings with widget and lock-screen setup, notification permission status, privacy control and theme selection. |

**Feature graphic alt text:** "Your tasks, at a glance" beside the Planner home widget and lock-screen card.

**App icon alt text:** White checkmark on a violet square.

The lock-screen card is an optional Android notification, not a replacement for the secure keyguard. Manufacturer and security settings may require expansion or unlock. No personal user data appears; only seeded demo tasks from a disposable emulator. Review the final images in the Console and replace them if the owner-signed build changes the visual design.

Dedicated foldable, tablet and Chromebook image sets and preview video are not included. The four direct phone UI captures meet the 1080×1920 recommendation; the additional two images illustrate actual system integrations. Physical-device screenshots may be added following phone acceptance.
