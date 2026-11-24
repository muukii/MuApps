# AGENTS.md: Brightroom (Apps/BrightroomApp)

Guidance for working in `Apps/BrightroomApp/`. The repository's `AGENTS.md`
and `coding-guide.md` still apply; this file adds what is particular to the
app. `docs/SPECIFICATION.md` describes what the app does: update it with every
change a user can see.

## What this app is

A native macOS photo editor on the open-source Brightroom engine
(`submodules/Brightroom`, FluidGroup/Brightroom). The editor came from
FluidGroup/Brightroom#361 and is product code here; Brightroom keeps what any
host needs to build an editor (the canvas, the preview source and the
components), and the app uses only its public API. See Brightroom's
`AGENTS.md`, "Building an editor on macOS", for that contract.

## Layout

- `Sources/BrightroomApp/`: the app target. `BrightroomApp` (the scene and its
  commands), `EditorWindow` (a window: Open Image…, the undoable binding, the
  title and subtitle), `OpenImageCommands` (File > Open Image…, which reaches
  the key window through `FocusedValues.openImage`), `FilterCatalog` (the
  presets), and `SampleImage` (Debug only: the generated photo of
  `-openSampleImage YES`). Keep the `WindowGroup`'s id: AppKit restores
  windows by it. Without one, SwiftUI names them after the root view's type,
  and after a rename of that view a saved window restores as no window.
- `Sources/PhotoEditor/`: the editor, a static framework. Its public API is
  `PhotoEditorView(document:filterGroups:)`, `PhotoEditorCommands` and
  `FilterGroup`; everything else is internal (`PhotoEditorModel`,
  `EditorSession`, `Adjustment`, `AdjustmentSection`, the views).
- `Tests/PhotoEditorTests/`: the editor's tests, a macOS unit-test bundle
  without a host, in Swift Testing.
- `Resources/BrightroomApp/` and `Resources/PhotoEditor/`: each target's
  String Catalog.

## Module rules

- **`PhotoEditor` is static.** BrightroomEngine and BrightroomUI are static
  products, so a dynamic `PhotoEditor` would hold a second copy of them and
  split the SwiftUI environment keys BrightroomUI declares (the comment in
  `Project.swift` says so).
- **Isolation.** `PhotoEditor` keeps `.frameworkTarget`'s nonisolated
  default, the setting the editor was written under; the app target is
  `MainActor` by default. Off-main work is `@concurrent`.
- **Imports.** MuApps turns on member import visibility, so every file
  imports each module it uses (`BrightroomEngine`, `BrightroomParametric`,
  `BrightroomUI`, `StateGraph`), and a target lists each module its files
  import in `Project.swift`.
- **Brightroom's API.** Only public API. When the editor needs something
  Brightroom does not offer, change Brightroom (a pull request there), never
  copy its internals here. The submodule moves only to commits on
  Brightroom's `main`.
- **Tests** use `@testable import PhotoEditor` only, and import Brightroom
  plainly: no internal or package Brightroom symbol.
- **Moved code** keeps a short copyright line, as `ToneCurveUI` does:

  ```swift
  //
  // Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
  //
  ```

## The editor's rules

These held in Brightroom's macOS editor and hold here.

- **The window owns the document.** `PhotoEditorView` edits it through a
  binding. Each completed operation is written to the binding once, never per
  gesture tick and never during a view update. A document compares by value,
  and `EditorSession` drops a write that leaves the feature equal; every write
  it makes commits first, so the document's `History` gets one step per
  write.
- **One operation is live at a time.** Any other action first writes it as
  its own step; an outside change (the window's undo, say) or the editor
  disappearing drops it.
- **Controls keep no value across time.** They end their operations at the
  mouse-up, the key-up (or when Command goes down, as AppKit then delivers no
  key-up) or each VoiceOver step. A deferred end (a key step that focus or
  the window left, or a wheel's drag that ends without its end) passes the
  operation's key, never its value. An operation the model ends first
  (another action writes it, or an outside change drops it) previews and
  writes nothing more until its control ends it. Brightroom's
  `ColorGradingWheel` follows the same rule (`onChange`, `onEnd`,
  `onDeferredEnd`).
- **The model keeps no binding.** `PhotoEditorModel`'s actions take the
  binding and act on its latest document; only the gray point's solve holds
  one, until its result is applied or dropped. The model never writes a
  document of another image.
- **One editor per image.** `PhotoEditorView` reads the image through
  `PreviewSourceReader` and gives its content `.id(document.source)`, so the
  canvas, the swatches, the histogram and the gray point share one decode and
  never see another image's pixels. The model also checks
  `previewSource.source == source` before an analysis or a gray point solve.
- **Observable state** is `@GraphStored`. A node notifies on every set, so
  assign display-rate values (zoom, pointer) only when they change.
- **Undo is the window's.** The editor never registers anything with an
  `UndoManager`. `EditorWindow` registers each write's reverse with the
  window's `UndoManager` inside the binding's setter, so an undo records the
  redo (registering from `onChange(of:)` would record a new undo instead). It
  removes the window's actions when another image opens and when the window
  goes. AppKit's `groupsByEvent` default puts the writes of one event in one
  undo group: a value in progress that an action writes first undoes
  together with the action. Never describe such a write as an undo step of
  its own.
- **Strings** are English, from String Catalogs, at their use sites:
  `Text("…", bundle: #bundle, comment: "…")` and
  `String(localized: "…", bundle: #bundle, comment: "…")` in `PhotoEditor`,
  and the main bundle in the app target. A format string takes positional
  arguments in the catalog, and no label is composed from words. A key used
  in several places has one comment that covers them all.

## When Brightroom adds a feature member

`AdjustmentSectionTests`, "Every member of the feature belongs to a section or
to the list of members no section owns", reads `ImageEditorFeature` and its
`Effects` through `Mirror` and fails when a member is neither owned by an
`AdjustmentSection` nor listed in `effectsNoSectionOwns` or
`featureMembersNoSectionOwns`. When a submodule update adds a member:

1. To give it a control, add an `Adjustment` case (its slider range, maximum
   and mapping), a row in its section's `content`, the member in that
   section's `copyMembers(from:to:)`, and the parameter in
   `section(containing:)`; then cover the mapping in
   `AdjustmentMappingTests`, set the member in the section tests' fixtures,
   and add the control to `docs/SPECIFICATION.md`.
2. Otherwise, add it to the list of members no section owns, with the reason
   (Reset and the section switches then leave it alone).

`FilterCatalog`'s presets are the app's: a preset's id names its look, so it
never changes once the preset ships.

## Build and test

From the repository root:

```bash
tuist install && tuist generate --no-open
xcodebuild -workspace MuApps.xcworkspace -scheme BrightroomApp \
  -destination 'platform=macOS' -skipMacroValidation -skipPackagePluginValidation build
xcodebuild test -workspace MuApps.xcworkspace -scheme PhotoEditorTests \
  -destination 'platform=macOS' -parallel-testing-enabled NO -skipMacroValidation
```

- The `PhotoEditorTests` scheme runs one test at a time: window tests contend
  for key status, the first responder and local event monitors. Xcode reads
  the scheme's setting; `-parallel-testing-enabled NO` covers the command
  line. Mark window suites `.serialized` as well.
- Tests that render need a GPU, and window tests a display awake. They
  guard themselves with `.enabled(if:)` (`MTLCreateSystemDefaultDevice()`,
  `hasActiveDisplay()`) and skip otherwise; say so when you report a run.
  Run window tests in a logged-in, unlocked session.
- `mise test` runs `PhotoEditorTests` in its macOS leg, after the iOS leg.
  It skips the leg, saying why, when the session is not on the console, the
  screen is locked or no display is awake, and it reports the tests the leg
  skipped (`docs/SPECIFICATION.md` at the repository root, "Local Build
  Coverage").
- MuApps builds do not extract strings into the catalogs. After adding or
  changing a string, build the target with `SWIFT_EMIT_LOC_STRINGS=YES` into
  a DerivedData of its own, sync, and delete that DerivedData:

  ```bash
  xcodebuild -workspace MuApps.xcworkspace -scheme BrightroomApp -destination 'platform=macOS' \
    -derivedDataPath /private/tmp/MuApps-DerivedData-strings \
    -skipMacroValidation -skipPackagePluginValidation SWIFT_EMIT_LOC_STRINGS=YES build
  xcrun xcstringstool sync Apps/BrightroomApp/Resources/BrightroomApp/Localizable.xcstrings \
    --stringsdata /private/tmp/MuApps-DerivedData-strings/Build/Intermediates.noindex/BrightroomApp.build/Debug/BrightroomApp.build/Objects-normal/arm64/*.stringsdata
  ```

  For the editor, sync `Resources/PhotoEditor/Localizable.xcstrings` from
  `PhotoEditor.build/Debug/PhotoEditor.build/Objects-normal/arm64/*.stringsdata`.

## Visual check

The app's Debug build opens a generated photo with `-openSampleImage YES`, so
a check needs no file access. Leave other running apps alone, and post no
input to the session.

1. Check that the screen is unlocked and the display awake
   (`CGSessionCopyCurrentDictionary`, `CGDisplayIsAsleep`); otherwise report
   that the check could not be done.
2. Build into a DerivedData of its own:
   `xcodebuild -workspace MuApps.xcworkspace -scheme BrightroomApp -destination 'platform=macOS' -derivedDataPath /private/tmp/MuApps-DerivedData-visual -skipMacroValidation -skipPackagePluginValidation build`.
3. Launch your own instance in the background:
   `open -g -n /private/tmp/MuApps-DerivedData-visual/Build/Products/Debug/BrightroomApp.app --args -openSampleImage YES -ApplePersistenceIgnoreState YES`.
   The last argument makes AppKit ignore windows saved by earlier runs: a
   saved window that no longer restores leaves the app with no window.
4. Find its window id by its PID with a short Swift script over
   `CGWindowListCopyWindowInfo`, then
   `screencapture -x -o -l <window id> <file>.png`, and look at the PNG.
5. Kill only that PID, and delete the DerivedData.

The feel of the trackpad and the mouse, VoiceOver and Full Keyboard Access
still need a person.
