# Calm Light — response to Guideline 4.2

## Confirmed rejection

Apple's email dated February 24, 2026 identifies **Guideline 4.2 — Design —
Minimum Functionality**. The reviewer found insufficient useful content and
features, and said the previously identified issues remained unresolved.
The review device was an iPad Air (5th generation).

- App: `6759037214`, version `1.0`
- Submission: `c1a6613c-0153-45b1-bf4e-800fc639ebf6`
- [Original review notification](https://mail.google.com/mail/u/?authuser=muukii.app%40gmail.com#all/19c90f5b1f60058c)
- [App Review submission](https://appstoreconnect.apple.com/apps/6759037214/appstore/reviewsubmissions/details/c1a6613c-0153-45b1-bf4e-800fc639ebf6)
- [Apple guideline 4.2](https://developer.apple.com/app-store/review/guidelines/#minimum-functionality)

This is a product-utility issue. Successful builds, signing, privacy declarations,
and an About screen do not establish that it has been resolved.

## Current evidence and limits

The current implementation provides three interactive scenes, controls for
their appearance, a session timer, and foreground keep-awake behavior. The
description and screenshots should demonstrate that complete lighting workflow.

The reviewed February binary was not reconstructed or compared with the current
source. Do not describe a capability as newly added since that review without
evidence. The available AmbientLight history in this repository starts in May.
Do not claim that a reviewer missed a feature or that approval is guaranteed.

Before resubmission, the owner should decide whether to present the current
lighting workflow for reconsideration or develop its utility further. For
example, saving and recalling a user's lighting settings could support repeated
use; it is only a product proposal and is not implemented by this preparation.
Do not add unrelated features solely to increase the feature count.

## Proposed reply — not sent

Use only after the owner approves the approach, build 11 is uploaded and attached,
and current iPhone/iPad screenshots and review information are saved. Adjust the
build number if another candidate replaces it. This draft does not assert that
the previous rejection is resolved.

```text
Thank you for the feedback under guideline 4.2. Calm Light is intended to provide a configurable ambient-light session using the iPhone or iPad display.

Please evaluate the current 1.0 (11) build with this workflow:

1. Tap Begin, then Scenes. Choose Amber Fog, Aurora, or Color Tide and tap Done.
2. Tap Adjust, then Fine Tune. Amber Fog provides color temperature from 1600 K to 2800 K, flicker, and brightness controls. Aurora has motion, flow, and color controls. Color Tide has gradient colors, stop positions, angle, and motion controls.
3. Select Timer to set a 15-minute, 30-minute, or one-hour light session. The app keeps the display awake while the light is active in the foreground. At the end of the session, it shows a black resting screen and permits automatic device sleep.
4. Tap the display to show or hide the controls. Touch and hold is also a shortcut to the scene switcher.

The light is generated interactively on the device, works offline, and uses HDR on supported displays. No account, payment, or external accessory is required. Scene brightness controls affect the rendered light rather than the system brightness setting. The app does not make medical or therapeutic claims.

We have provided current iPhone and iPad screenshots and detailed review instructions to show this workflow. If this still does not meet guideline 4.2, we would appreciate clarification of the remaining concern so that we can address it in the product.
```

## Submission gates

- Owner review of the 4.2 response and the product's utility.
- Physical-device checks of HDR, energy/thermal behavior, the full timer duration,
  and automatic-sleep behavior.
- Reviewer contact fields, age-rating questionnaire, published privacy text,
  App Privacy and account-agreement checks.
- Upload and processing of the new build, attachment to version 1.0, and current
  screenshot/metadata replacement.
- Confirmation of the release setting: it currently publishes automatically
  after approval.

No reply, upload, submission, or release was performed during preparation.
