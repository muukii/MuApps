---
name: tinycurve-storybook-visual-check
description: "Launch and visually verify an exact Tinycurve StorybookKit page with the repository's all-static iOS Simulator host. Use after Tinycurve SwiftUI changes, when replacing an unreliable Xcode Canvas check, or when a source-qualified #Preview must be selected deterministically."
---

# Tinycurve Storybook Visual Check

Use `TinycurveStorybook` to run existing `#Preview` declarations through a normal
iOS application process. Load the `device-interaction` skill before inspecting
or operating Simulator UI.

## Project contract

- Repository: `/Users/hiroshi.kimura/.ghq/github.com/muukii/MuApps`
- Workspace: `MuApps.xcworkspace`
- Scheme and target: `TinycurveStorybook`
- Configuration: `Debug`
- Bundle identifier: `app.muukii.journal.storybook`
- Supported runtime: iPhone or iPad Simulator
- Setup: `tuist install`, then `tuist generate --no-open`
- Artifact directory: `.tmp/storybook-evidence/`

Do not substitute the production `Tinycurve` target. The Storybook target owns
the complete all-static UI graph, links `StorybookKit`, and uses `-all_load` to
retain Preview registry records. It deliberately does not initialize the vault,
CloudKit, notifications, or sharing runtime.

The no-argument app presents the interactive Storybook catalog. A valid exact
page request resolves to `StorybookViewport` at the window root, without the
catalog's navigation chrome. This is intentional: previews that own a root
`NavigationStack` must not compete with Storybook's navigation path.

## Build and install

1. Run the setup commands when manifests or package resolution changed.
2. Resolve an available iPhone or iPad Simulator with `xcrun simctl list`.
   The integration was initially verified with iPhone 17 Pro on iOS 26.5.
3. Build with the resolved destination:

   ```bash
   xcodebuild -workspace MuApps.xcworkspace \
     -scheme TinycurveStorybook \
     -configuration Debug \
     -destination 'platform=iOS Simulator,id=<simulator-udid>' \
     build
   ```

4. Resolve `TARGET_BUILD_DIR` and `WRAPPER_NAME` from
   `xcodebuild -showBuildSettings`, boot the same Simulator, and install the
   resulting `TinycurveStorybook.app` with `xcrun simctl install`.

Reuse the installed application for later page checks when neither its sources
nor dependencies changed.

## Select and launch the exact page

Read the current `#Preview` declaration to obtain its exact name and positive
line number. Use the compiler `#fileID`, not an absolute path. Pass every value
as a separate process argument:

```bash
xcrun simctl launch --terminate-running-process \
  <simulator-udid> \
  app.muukii.journal.storybook \
  --storybook '<page-name>' \
  --storybook-file '<module/file.swift>' \
  --storybook-line '<line>'
```

Selection is exact. Never fuzzy-match or silently fall back to the catalog. For
an empty or hyphen-led name, pass `--storybook` followed by the single argument
`--storybook-name=<page-name>`.

Current source-qualified probes are:

- `Creation Composer Content States` —
  `TinycurveStorybook/CreationComposerInputBar.swift:742`
- `Text Content` — `AppUIComponents/TextContentView.swift:190`
- `Shared Link` — `JournalShareUI/JournalShareView.swift:261`

Line numbers may move after source edits; locate the declaration again before
launching.

## Verify before capture

1. Wait for the app to settle and inspect its accessibility hierarchy.
2. Require the root identifier
   `storybook.page|<name-byte-count>:<name>|<fileID-byte-count>:<fileID>|<line>`.
3. Reject `storybook.launch.failure`, the catalog, normal Tinycurve startup, a
   different same-name page, or a crashed process.
4. Confirm the requested content is visible and inspect clipping, overlap,
   missing content, and unintended loading or presentation state.
5. Capture a clean screenshot under `.tmp/storybook-evidence/` only after the
   exact identifier is verified.
6. End the device-interaction session after success or failure.

## Fail honestly

Stop at the failed stage and report its concrete diagnostic. A successful
build does not prove exact page resolution or rendered UI. Native macOS is not
supported by this initial Storybook target, and physical-device automation has
not been established.
