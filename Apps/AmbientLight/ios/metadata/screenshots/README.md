# Calm Light screenshot candidates

Captured on 2026-09-27 from the local Release simulator build, version 1.0 (11).
These are unedited native JPEG screenshots from `simctl io screenshot --type=jpeg`.
Every file is RGB without alpha. They have not been uploaded to App Store Connect.
File dimensions, hashes and capture times are recorded in `manifest.json`.

## Candidate files

| Device | Dimensions | Files |
| --- | --- | --- |
| iPhone 18 Pro Max, iOS 27.0 | 1320 × 2868 | `en-US/iphone-6.9/01-introduction.jpg`, `02-amber-fog.jpg`, `03-aurora.jpg`, `04-color-tide.jpg`, `05-fine-tune.jpg`, `06-timer.jpg` |
| iPad Pro 13-inch (M5), iPadOS 27.0 | 2064 × 2752 | `en-US/ipad-13/01-introduction.jpg`, `02-amber-fog.jpg`, `03-aurora.jpg`, `04-color-tide.jpg`, `05-fine-tune.jpg`, `06-timer.jpg` |

The iPhone Amber Fog and both Aurora images show the scene title and Scenes /
Adjust / Timer dock. Fine Tune and Timer demonstrate the app's controls. Both
Color Tide images and the iPad Amber Fog image show the light with its controls hidden.
Prioritize the visible controls and Fine Tune / Timer when explaining functionality.

## Verification performed

- iPhone: Begin dismisses the introduction; About shows Privacy Policy, Contact
  Support and the full CIE attribution; Done returns to the light. Scene swipes
  traverse Amber Fog, Aurora and Color Tide, with the matching title, artwork and
  position. Adjust and Fine Tune open. Starting 15 min produces a countdown
  (14:56 observed), and Stop Timer returns to the light. Opening Fine Tune, going
  Home and reopening the app confirms the sheet closes when the app becomes inactive.
- iPad: Begin reaches the light. About opens with Privacy Policy, Contact Support
  and full CIE attribution, and Done closes it. Adjust opens the Amber Fog Fine Tune
  sheet with Color Temperature, Flicker and Brightness visible. The final screenshot
  confirms this presentation; the automation action did not return a UI snapshot.
  During the additional capture pass, Scenes swipes traversed Amber Fog, Aurora
  and Color Tide in both directions with the matching title and position. Done
  returned to the full-screen light. Timer opened with 15 min, 30 min and 1 hour
  presets, captured before starting a countdown over Amber Fog.
- Screenshots were visually inspected for the displayed content and layout. No
  overlapping or clipped visible controls were found in these captured states.

## Remaining verification

- iPad timer start/stop and background sheet dismissal remain untested. The initial
  simulator verification had limited coverage because remote automation timed out;
  the additional capture pass successfully verified scene switching and opening
  the Timer sheet.
- Timer expiration, screen sleep, HDR output on physical hardware, landscape,
  larger text sizes and VoiceOver remain unverified in this run. Screenshots do
  not establish physical HDR brightness or timer expiration behavior.
- Privacy Policy and Contact Support labels were verified in the About sheet.
  Their external destinations were not opened during this simulator verification.

## Capture provenance

Both simulators were created for this check and shut down afterward. Existing
simulators were not reset or shut down.

For the additional iPad captures, only the dedicated iPad was booted and then shut
down. Its installed app was verified as version 1.0 (11), with the same executable
SHA256 recorded in `manifest.json`. No reinstall or data reset was performed.

- `AmbientLight Review iPhone 18 Pro Max`: `912929EC-8778-4819-9097-40AEDA82C2D6`
- `AmbientLight Review iPad Pro 13 M5`: `D80B2183-630B-4DEF-B419-1D7AB83F1FA8`

English was selected with process launch arguments. The final iPhone introduction
was recaptured using the standard UserDefaults launch overrides
`-hasSeenLightIntroduction NO -currentPage 0`; the main Amber Fog image used
`-currentPage 0`. Other scene images followed UI scene selection. No source change
or image editing was used to stage these states.

Earlier RGBA PNG captures were moved to
`.tmp/ambientlight-release-prep/raw-png-evidence/` and are not submission candidates.
About verification images are in `.tmp/ambientlight-release-prep/iphone-about.png`
and `.tmp/ambientlight-release-prep/ipad-about.jpg`.
