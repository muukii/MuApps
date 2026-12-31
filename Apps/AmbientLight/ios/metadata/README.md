# Dusklit (formerly Calm Light) — App Store submission preparation

## Status

Prepared on 2026-09-27; the store text was rewritten and saved to version 1.1 on
2026-12-28. Nothing has been submitted to App Review or published.
The public privacy policy was replaced on 2026-12-29.

- [English metadata and review notes](en/app-store.md)
- [Japanese metadata and review notes](ja/app-store.md)
- [Published privacy policy](../docs/PRIVACY_POLICY.md)
- [Guideline 4.2 evidence and response draft](review-response.md)

The current app interface is English-only. Japanese metadata does not add a
Japanese app localization. Both descriptions disclose the interface language.

> **Checked again on 2026-12-28 through the App Store Connect API.** Version
> `1.0` is now `READY_FOR_DISTRIBUTION`, and version `1.1` is
> `PREPARE_FOR_SUBMISSION`. The rejection, version and build notes below were
> written on 2026-09-27 and are out of date. The store text in `en/` and `ja/`
> was rewritten for 1.1 under the name Dusklit and saved to that version on
> 2026-12-28. The [1.1 screenshots](screenshots/1.1/README.md) were uploaded the
> same day. The App Review Notes have not been uploaded, and nothing has been
> submitted for review.
>
> **Renamed on 2026-12-29:** the preparing version `1.1` is now `2.0`, with the
> same store text and screenshots. Where the files here say 1.1, they mean this
> version. Build 19 is the first one uploaded as 2.0. The App Review Notes were
> saved to 2.0 the same day, and its review contact is filled in.

> **3.0, on 2026-12-31:** version 2.0 is on the App Store. Version `3.0` (iPhone and
> iPad) exists in App Store Connect, and build 26, which has the
> weather and the Instagram button, is uploaded. The store text and the
> App Review Notes in `en/` and `ja/` are rewritten for 3.0 but not saved there yet.
> The poster and weather sections of the privacy policy are not published yet. Nothing has been
> submitted for review.
>
> **Apple TV joins 3.0:** its text is in `app-store-tvos.md`, in `en/` and `ja/`. The deploy
> catalog now lists tvOS, so the next upload creates the tvOS version 3.0 and sends its
> first build. None is uploaded yet. The Apple TV section of the privacy policy has to be
> published too, and its full text entered as the Apple TV privacy policy.

## Existing App Store Connect record

Verified in App Store Connect on 2026-09-27.

| Field | Observed value |
| --- | --- |
| App | Calm Light |
| Apple ID | `6759037214` |
| Bundle identifier | `app.muukii.ambientlight` |
| Primary locale | `en-US` |
| Version | `1.0` |
| Version ID | `08abc84f-cca2-4c41-b740-ed451d9f570f` |
| Version status | `REJECTED` |
| Release setting | `AFTER_APPROVAL` — automatic release after approval |
| Existing copyright | `Muukii` |
| Price checked | Free in Japan and the United States; base territory United States |
| Privacy policy URL | <https://muukii.craft.me/QsAqRHnuZRwvOW> |
| Support URL | <https://muukii.craft.me/QsAqRHnuZRwvOW> |
| Public support email | `muukii.app@gmail.com` |

The URL opens the public page **Privacy Policy - Dusklit**, which includes the
support email. Its text was replaced on 2026-12-29 and also covers version 1.0,
which is still named Calm Light.

## Remaining submission work

**The existing rejection is Guideline 4.2 — Design: Minimum Functionality.**
Apple's 2026-02-24 review email was read and matched to
submission `c1a6613c-0153-45b1-bf4e-800fc639ebf6`, which reports a repeated rejection and review on an
iPad Air (5th generation). Demonstrating adequate product value remains an
unresolved submission requirement. Adding privacy access and About alone does
not establish that this rejection is resolved. The current scene, adjustment,
and timer features can be explained to App Review, but they have not been
compared with the rejected binary to establish which are new.

The read-only App Store Connect validation reported:

- Missing review contact first name, last name, email, and phone number. The
  public support email is known; the private review contact fields still need
  to be chosen and entered.
- The attached build is expired for TestFlight. All ten existing builds
  (build numbers 1–10) are expired for TestFlight. That fact alone does not
  establish whether a build can be used for App Store review. The current
  source changes nevertheless need a new build: the local candidate is
  version 1.0, build 11, which must be uploaded, processed, checked, and attached.
- Unanswered `socialMedia` and `socialMediaAgeRestricted` age-rating fields.
  The current app has neither capability; confirm the current questionnaire
  and save the appropriate answers in App Store Connect.
- A copyright-year warning. `2026 Muukii` is a proposal; confirm the rights
  holder and year before applying it.
- No cached App Store web session for checks that require web authentication.

The Guideline 4.2 rejection must be addressed before resubmission. These files
do not establish that it has been resolved. Current
pricing was verified as free in Japan and the United States, with the United
States as the base territory. Prices in other territories, country
availability, account agreements, and the intended release setting still need
confirmation before submission. The current release setting would publish
automatically after approval.

The screenshot API confirms one existing `APP_IPHONE_65` image, `Frame 7.png`,
with processing state `COMPLETE`. There is no iPad screenshot set. Inspect the
existing image's content and agreement with the release build, and add the
required iPad set. No new screenshots have been uploaded as part of these
drafts.

Verified local build evidence:

- Regeneration, Simulator build, and iOS Release archive succeeded.
- Signed IPA export succeeded; code-signature verification passed with an
  Apple Distribution identity and a distribution provisioning profile.
- The packaged app reports version 1.0, build 11, and contains the UserDefaults
  privacy manifest, candle color-data credits, compiled Metal shaders, and
  1024-pixel app icons verified with `assetutil`.
- Comparing ContentView with its saved pre-task baseline confirmed that the
  earlier uncommitted changes are preserved and this preparation adds only the
  About integration to that file.

IPA: [AmbientLight.ipa](../../../../.tmp/ambientlight-release-prep/export-1.0-11/AmbientLight.ipa)

SHA-256: `b131f6c6ac1146049c86be098ede2cce1f46c36dc1e3ce911dbeaa8f1a9f42b3`

The IPA has not been uploaded. Local archive/export and signature verification
do not establish Apple processing, screenshot accuracy, or App Review readiness.

## Deploy with mise

Run from the MuApps repository root:

```bash
# Check the app configuration, tools, and existing 1Password credentials.
mise deploy AmbientLight --dry-run

# Archive the current source and upload its iOS build to App Store Connect.
mise deploy AmbientLight
```

When intentionally deploying the current uncommitted changes, use:

```bash
mise deploy AmbientLight --allow-dirty
```

The command asks for upload confirmation, installs Tuist dependencies,
generates the workspace, archives the Release scheme, and exports/uploads it
with distribution signing. It uses the existing credentials configured in
the gitignored `.mise.local.toml`. Output is saved under
`build/appstoreconnect/AmbientLight-<timestamp>-<pid>/iOS/`.

This uploads the build; metadata, screenshots, and App Review submission are
separate steps. `--allow-dirty` does not commit or stash any changes. The local
source version is currently 1.0 (11); Xcode manages the build number during
upload, so check the resulting build in App Store Connect.

Verified on 2026-09-27: `mise deploy AmbientLight --dry-run` passed, including
1Password credential resolution. No archive or upload was performed by this
verification.

## Product facts used in these drafts

- iPhone and iPad app; current shared minimum deployment target is iOS/iPadOS
  26.1. No native macOS target is configured for AmbientLight.
- One light that follows the sun and the moon, in two forms (Border, Sides) and
  two frames (Full Screen, Capsule). Its pattern of movement changes every day.
- Tap to reveal the controls: the Screen Brightness slider at the leading edge,
  a ruler of the hours at the trailing edge (24 hours either way, with Now), and
  a sheet with the light timer. Raised, the sheet also has Light and Frame.
- The slider changes the device's screen brightness; the earlier level returns
  when the app leaves the foreground or the timer ends.
- Timer choices: 15 minutes, 30 minutes, and one hour. Expiration covers the
  light with a black resting screen and permits automatic device sleep.
- The foreground app keeps the screen awake while the light is active.
- HDR rendering depends on the display.
- The Sky Light widget comes in small, medium and large. It aims for a new light
  every ten minutes, which iOS may delay.
- Approximate location is optional and stored only on the device. It leaves the device only
  for Apple Weather, while the weather is on (off by default), and for the map.
  Apple Maps provides the map in Settings.
- No account, in-app purchase, ads, or analytics SDK.

These facts were updated on 2026-12-29 from [the specification](../../../../docs/SPECIFICATION.md).

The drafts make no claims about ambient audio, projector output, therapeutic
effects, saved custom scenes, or Japanese app UI. Accessibility support and
physical-device HDR, thermal, battery, and lifecycle behavior require their
own verification.

## Screenshots

Current candidates are in [screenshots](screenshots/README.md): six iPhone
images at 1320 × 2868 and six iPad images at 2064 × 2752. They are native
Simulator JPEG captures without alpha, taken from the Release build. They have
not been approved or uploaded. Review their composition before replacing the
old App Store assets.

[Editable Figma artwork](screenshots/figma/README.md) is also prepared for the
iPhone 6.5-inch slot: five Japanese and five English frames at 621 × 1344,
exported at 2×. All ten saved JPEGs were verified at 1242 × 2688, RGB, without
alpha. These assets have not been uploaded.

[Editable iPad artwork](screenshots/figma/ipad-13/README.md) adds five Japanese
and five English frames at 1032 × 1376, exported at 2×. All ten saved JPEGs
were verified at 2064 × 2752, RGB, without alpha. Text and tablet bezels remain
editable; the images use actual iPad captures. These assets have not been
uploaded.

## Runtime verification

- iPhone 18 Pro Max, iOS 27 Simulator: introduction/Begin, About and Done,
  privacy/support/credit rows, all three scenes, Adjust/Fine Tune, timer
  start/countdown/stop, and Fine Tune dismissal after Home and reopening passed.
- iPad Pro 13-inch (M5), iOS 27 Simulator: introduction/Begin, main light,
  About and Done, Amber Fog Fine Tune, switching among all three scenes, and
  opening the idle Timer sheet were verified. Timer start/countdown/stop and
  background transitions remain unverified on iPad.
- Both dedicated verification simulators were shut down afterward. Existing
  user simulators were preserved.
- Actual policy-page loading was verified separately in the desktop browser;
  the in-app external-link handoff and mail-app behavior still need device QA.
- Physical-device HDR, energy/thermal behavior, full 15-minute timer expiration,
  and automatic sleep remain unverified. The full MuApps test gate was not run.
- Independent review of the scoped source changes found no actionable issue;
  the privacy manifest and whitespace checks passed.

### Screenshot reference and requirements

Historical QA images are available under `.tmp/ambient-candle`,
`.tmp/ambient-remove-solar`, and `.tmp/ambient-safearea`. These are reference
material, not approved store assets. Most are 1206 × 2622 iPhone or
1668 × 2420 iPad captures, and some show retired scenes.

For a replacement set, capture the current release candidate at one accepted
size for each required device family:

| Device set | Accepted portrait sizes |
| --- | --- |
| iPhone 6.9-inch | 1320 × 2868, 1290 × 2796, or 1260 × 2736 |
| iPhone 6.5-inch fallback | 1284 × 2778 or 1242 × 2688 |
| iPad 13-inch | 2064 × 2752 or 2048 × 2732 |

Apple accepts 1–10 PNG/JPEG screenshots without alpha or transparency. A
13-inch iPad set is required because this app supports iPad. Suggested subjects
are the three scenes, scene selection, Amber Fog Fine Tune, and Timer. Japanese
store assets should retain the actual English UI unless the app is localized
and that localization is verified.

## Privacy and export declarations

The source supports a proposed **Data Not Collected** answer for the app. Apple Weather
does not change this: Apple's [App privacy details](https://developer.apple.com/app-store/app-privacy-details/)
say "You are not responsible for disclosing data collected by Apple" (read on 2026-12-31;
the page does not name WeatherKit), and the developer receives nothing. Check
the final packaged app and dependency/privacy report before saving the answer.
The local preferences use UserDefaults; its privacy manifest reason is
`NSPrivacyAccessedAPICategoryUserDefaults` / `CA92.1` for app-private settings.
Confirm `PrivacyInfo.xcprivacy` is bundled in the release archive.

`ITSAppUsesNonExemptEncryption = false` is already specified in the project.
It matches the inspected app source; verify the key in the archived plist.

The public policy is up to date as of 2026-12-29. Its URL is used in App Store
Connect and by the app's Settings.

## Field limits

The metadata files separate proposed field values from internal notes. Copy
only the content inside each field's code block.

| Field | Limit |
| --- | --- |
| Name / subtitle | 30 characters each |
| Promotional text | 170 characters |
| Description | 4,000 characters |
| Keywords | 100 UTF-8 bytes, including commas |
| Review notes | 4,000 bytes |

What's New is not available for the first version. No What's New text is
included for version 1.0.

## Official references

Requirements were checked against Apple's documentation on 2026-09-27.

- [App information](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information)
- [Version metadata and review information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)
- [Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)
- [App privacy details](https://developer.apple.com/app-store/app-privacy-details/)
- [Required reason APIs](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api)
- [UserDefaults reason definitions](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons)
- [Privacy policy requirement, guideline 5.1.1](https://developer.apple.com/app-store/review/guidelines/#data-collection-and-storage)
- [Age-rating questionnaire](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating/)
- [Encryption declaration](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption)
- [Current minimum SDK requirement](https://developer.apple.com/news/upcoming-requirements/?id=04282026a)
