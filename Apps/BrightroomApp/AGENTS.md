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

The editor renders its adjustments with GradingKit
(`submodules/BrightroomGradingKit`, FluidGroup/BrightroomGradingKit, a
private repository): calibrated calculations that a host installs into
Brightroom's `AdjustmentRendering` setup. See "Rendering".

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
  `EditorSession`, `PhotoEdit`, `Adjustment`, `AdjustmentSection`,
  `AspectRatioSelection`, the views).
- `Tests/PhotoEditorTests/`: the editor's tests, a macOS unit-test bundle
  without a host, in Swift Testing, with their fixture files in
  `Resources/`.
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
  imports each module it uses (`BrightroomEngine`, `BrightroomGradingKit`,
  `BrightroomParametric`, `BrightroomUI`, `StateGraph`), and a target lists
  each module its files import in `Project.swift`.
- **Brightroom's API.** Only public API. When the editor needs something
  Brightroom does not offer, change Brightroom (a pull request there), never
  copy its internals here. The submodule moves only to commits on
  Brightroom's `main`. Its gitlink, ea3dee17, still lacks what the editor
  uses: Vibrance (FluidGroup/Brightroom#364, already on `main`, which
  GradingKit needs too) and four changes not merged yet: the macOS canvas
  commands and editor components (FluidGroup/Brightroom#363, branch
  `macos-canvas-components`) and, on top of it, macOS crop editing
  (Brightroom's local branch `macos-crop`), the `whites` and `dehaze`
  members of `ImageEditorFeature.Effects` (local branch `editor-effects`),
  and non-destructive RAW development (FluidGroup/Brightroom#365, branch
  `codex/non-destructive-raw-development`), which "RAW photos" uses. Until
  they are merged, a development checkout of `submodules/Brightroom`
  carries Brightroom's local branch `raw-integration`, unstaged: a merge of
  `macos-crop` and `editor-effects`, then of #365, with the fixes the merge
  needed (#365's loader made public as #363 wants it, `load()` keeping the
  development asked for last) and those a review of it found: `load()`
  waits for a development asked while it waits, a default RAW export is
  tagged for its depth, and the macOS canvas draws new pixels with the
  feature of the same update, without which the RAW approximation flashes
  for a frame when the developed pixels arrive. `git submodule update`
  replaces it; then move the gitlink to Brightroom's `main`.
- **GradingKit** is a submodule like Brightroom, and its gitlink too moves
  only to commits on GradingKit's `main`. GradingKit depends on Brightroom
  by URL; `Tuist/Package.swift`'s local Brightroom has the same identity
  and takes its place, so GradingKit builds against the Brightroom
  checkout.
- **GradingKit's Tuist settings.** Tuist does not run GradingKit's
  build-tool plugin, which compiles its kernels under SwiftPM, so
  `Tuist/Package.swift` makes `BrightroomGradingKit` a dynamic framework
  (`productTypes`) and gives it the plugin's Metal flags and the
  `BRIGHTROOM_GRADINGKIT_DEFAULT_LIBRARY` condition (`targetSettings`), as
  GradingKit's `runtime.md` ("Tuist external packages") says. A static
  GradingKit or a missing setting builds, and fails only at runtime (see
  "Rendering").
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
  and `EditorSession` drops a write that leaves the edit equal (`PhotoEdit`:
  the feature, and a RAW photo's development); every write it makes commits
  first, so the document's `History` gets one step per write, development
  included.
- **One operation is live at a time.** Any other action first writes it as
  its own step; an outside change (the window's undo, say) or the editor
  disappearing drops it. In crop mode the canvas holds the crop's operation
  (see "Crop").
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
  canvas, the swatches, the histogram and the gray point share one decode
  (for a RAW photo, one development at a time; see "RAW photos") and never
  see another image's pixels. The model also checks
  `previewSource.source == source` before an analysis or a gray point solve.
- **Observable state** is `@GraphStored`. A node notifies on every set, so
  assign display-rate values (zoom, pointer) only when they change.
- **Undo is the window's.** The editor never registers anything with an
  `UndoManager`. `EditorWindow` registers each write's reverse with the
  window's `UndoManager` inside the binding's setter, so an undo records the
  redo (registering from `onChange(of:)` would record a new undo instead). It
  removes the window's actions when another image opens and when the window
  goes. AppKit's `groupsByEvent` default puts the writes of one event in one
  undo group: a value in progress, or a crop operation in progress, that an
  action writes first undoes together with the action. Never describe such a
  write as an undo step of its own.
- **Strings** are English, from String Catalogs, at their use sites:
  `Text("…", bundle: #bundle, comment: "…")` and
  `String(localized: "…", bundle: #bundle, comment: "…")` in `PhotoEditor`,
  and the main bundle in the app target. A format string takes positional
  arguments in the catalog, and no label is composed from words. A key used
  in several places has one comment that covers them all.

## Rendering

- **One rendering, the model's.** `PhotoEditorModel.adjustmentRendering`
  holds the calculations the editor renders its adjustments with; by
  default `AdjustmentRendering.gradingKit`, a setup with GradingKit's
  `GradingImplementation()` installed
  (`AdjustmentRendering+GradingKit.swift`). The canvas
  (`.adjustmentRendering(model.adjustmentRendering)`), the filter
  swatches (`FilterSwatch.render`), the histogram's analysis
  (`OutputAnalysis.analyze`) and the gray point (`GrayPoint.solve`) all take
  it, so the histogram, a solved gray point and the swatches agree with the
  photo. Pass it to every route that renders the feature, export
  (`document.render(adjustmentRendering:)`) included when it comes, never
  `.standard` or a setup of its own. Tests of the editor's logic may give
  the model `.standard`. `PhotoEditorWindowTests` checks that the canvas and
  the swatches render with the model's rendering, and
  `AdjustmentRenderingTests` that the analysis and the gray point do.
- **What GradingKit calculates.** Exposure, Highlights, Shadows, Whites,
  Blacks, Vibrance, Saturation, Color Grading, Texture, Clarity, Dehaze and
  the grain (`GrainFeature.CameraRaw`), also inside a filter preset. Contrast,
  white balance, brightness, the vignette, fade and the blurs keep
  Brightroom's calculations. The values the editor writes mean the same
  either way; GradingKit changes how they look (`docs/SPECIFICATION.md`,
  "Rendering"). A negative `HighlightsFeature` value, which the editor does
  not write, differs: GradingKit brightens the highlights, and Brightroom
  leaves them as they are (see "The inspector's cards"). On a RAW photo,
  Exposure is the RAW development's (Core Image's RAW decoder), not
  GradingKit's, and its approximation is Core Image's linear exposure (see
  "RAW photos").
- **A missing kernel library fails at runtime, quietly**, and only once an
  adjustment GradingKit calculates is set. GradingKit throws
  (`GradingImplementation.RenderingError.missingLibrary`, or
  `FeatureEvaluationError.kernelUnavailable` around it) and never falls
  back to Brightroom's calculations. The canvas then shows its failure view
  in place of the photo and the histogram gets no analysis, each with a
  line in the log, and a swatch shows the unedited thumbnail without one.
  The gray point measures only the preset, Exposure and brightness, so it
  rejects a click (as outside the image, with a line in the log) only when
  the preset or Exposure needs a GradingKit calculation.
  `AdjustmentRenderingTests` renders every control through the editor's
  rendering and fails then, so run it after changing the Tuist settings or
  the GradingKit submodule.

## RAW photos

Brightroom opens a RAW file as a RAW source (`SourceImage.kind`), and the
document holds a `RAWDevelopment`, white balance and exposure applied to the
RAW before the feature (FluidGroup/Brightroom#365; see "Module rules"). The
editor edits a `PhotoEdit`, the feature and that development, and writes it
through the document's `edit`, whose setter calls `setRAWDevelopment(_:)`.

- **Exposure is the only control in RAW development.** On a RAW photo the
  Light card's Exposure writes `rawDevelopment.exposureEV`, on the slider's
  scale (±100 is ±1.8 EV), and never `effects.exposure`
  (`Adjustment.apply(sliderValue:to:)` over a `PhotoEdit`). RAW development
  has nothing else the cards show, so Contrast, Highlights, Shadows, Whites,
  Blacks, Temp and Tint (a `WhiteBalanceFeature`), the White Balance
  Selector and the rest stay effects after development. Do not fake them
  in the development; give them a place there only when Brightroom does.
- **Light owns the development's exposure**, in its switch, its kept values
  and Reset Section (`AdjustmentSection`'s functions over a `PhotoEdit`).
  Reset and Revert to Original return the whole development to the shooting
  settings, `RAWDevelopment()`: no card shows its white balance, which the
  editor never writes. An `effects.exposure` a RAW document already has
  stays an effect after development: the Exposure row shows the
  development, and Light's switch, Reset Section, Reset and Revert remove
  it, as a member like any other. The editor never moves it into the
  development, which would change how the photo looks at an unrelated
  write.
- **The editor asks for the document's development.** `PhotoEditorContent`
  calls `load(rawDevelopment: document.rawDevelopment)` in a `.task` keyed by
  the loader and the development, never `load()` alone, which prepares the
  development asked for last (the shooting settings until one is asked
  for). The canvas asks the shared loader for the same development, and the
  two requests share one preparation. The canvas, the swatches, the
  histogram and the gray point then read the developed pixels; the swatches
  render again for them (`FilterStrip` keys by the thumbnail).
- **Until the pixels are developed, the exposure is approximated.** The
  loader develops the full-resolution RAW for each development it is asked
  for, about 0.15 seconds for a 12-megapixel RAW on Apple silicon, and the
  canvas shows only the document's development: it has nothing like
  `displayedFeature(_:)` for one that is not written. So a drag writes
  nothing and develops nothing: the model records which
  development each preview source was prepared for
  (`previewSourceDidLoad(_:rawDevelopment:)`, when the editor's request
  returns, also for pixels that arrived while a request a later write
  replaced was waiting), and `canvasFeature(of:previewSource:)` applies the
  exposure the pixels lack first, where the development applies it: a
  `LinearExposureFeature` (Core Image's linear exposure, which GradingKit
  does not replace) in a filter put in place of the preset, ahead of the
  photo's own (`PhotoEdit.feature(forPixelsDevelopedWith:)`). It shows
  during a drag, after a write until its pixels arrive, and for Show
  Original, whose development is the shooting settings. The histogram and
  the gray point take that feature over the same pixels. It matches the
  development of a demosaiced RAW such as Apple ProRAW; a camera's sensor
  data develops differently (see `docs/SPECIFICATION.md`, "RAW photos").
- **Undo** needs nothing of its own: a write's `History` step and the
  window's undo action hold the development with the feature, and the
  editor asks for the restored development like any other.
- **Tests** open `Tests/PhotoEditorTests/Resources/Bayer.dng`, a 256 × 320
  synthetic Bayer DNG copied from Brightroom's tests
  (`Fixtures.makeRAWImage()`), from its bytes as the app opens a file.

## Crop

Crop mode is Brightroom's crop component, `ImageEditorCanvas` with
`.editingTarget(.crop)`. Its contract is Brightroom's `AGENTS.md`
("Building an editor on macOS") and the docs of the canvas's crop
modifiers, `CropGuide` and `ImageEditorCanvasProxy`; read them before
changing crop here.

- **The canvas writes the crop, once per completed operation.** The editor
  passes `appliesCropAfterEachOperation()`, so the canvas writes each
  completed crop operation (a guide resize, an image move once it rests, a
  run of arrow keys, a straighten edit, a turn, a reset, a lock that changes
  the crop) through `model.canvasBinding(for:)`, and nothing for a load, a
  reload (the window's undo), the first lock, an unlock or the guide's way
  back to the centre. Each write is an `EditorSession` commit and one undo
  action of the window, as the model's writes are. Keep the opt-in: it makes
  each crop operation an undo action of its own. Without it the canvas
  writes only when the crop is applied or crop mode ends, so one Undo would
  take back every crop operation since then.
- **A crop operation in progress is written before any other action.**
  `beginAction` writes the live value, then in crop mode calls
  `canvasCommands.applyPendingCrop()`, which has the canvas write a crop
  operation in progress as its own write, before the action's. Every action
  that writes the document while cropping goes through `beginAction`: one
  live operation at a time, and a crop the canvas did not write (Revert's)
  is an outside change to it, which drops the operation. The canvas's own
  commands (a turn, Reset Crop) write an operation in progress first in the
  same way. The writes of such an event are two `History` steps and, under
  AppKit's `groupsByEvent`, one undo action: never call them undo steps of
  their own.
- **Command-Z and Shift-Command-Z write a crop operation in progress
  first.** To the canvas the window's undo or redo is an outside change: one
  that moves the crop drops an operation in progress, and one that keeps the
  crop (the undo of an exposure, say) lets it finish and write afterwards,
  which registers a new undo action and clears Redo. Either way Undo would
  take back a step under the operation. So `UndoKeyMonitor` calls
  `applyPendingCrop()` as either key goes down, before the menu bar's Undo
  or Redo runs, and the operation becomes the step that Undo takes back. It
  passes the key on, and the editor touches no `UndoManager`. Undo chosen
  from the Edit menu with the pointer passes no key, so it is not covered;
  an operation is rarely still in progress by then, since the canvas writes
  an image move 0.2 seconds after its last input.
- **Leaving crop mode needs no command.** The canvas writes an operation in
  progress as its editing target leaves `.crop`, so the model only changes
  the tool. Never call into the canvas from the inspector's binding setter
  or during a view update.
- **The panel's values are the canvas's inputs** (`CropControls`): the lock,
  from `AspectRatioSelection`, and the straighten angle with `isEditing`.
  The canvas changes them itself (a turn turns the lock, a reset unlocks it
  and levels the crop, a loaded crop that lacks the locked ratio unlocks it)
  and reports them through `onCropGuideChange`. `cropGuideDidChange(_:)`
  follows the lock only in crop mode, because outside it the canvas only
  holds the lock it was given, and the angle only while the straighten
  slider is in no operation. Passing a value again never restores what the
  canvas changed; follow its report.
- **Straighten follows the control rule above.** Its previews pass
  `isEditing: true`, so the canvas shows them and records nothing; its end,
  or its deferred end, records. A rotation, a ratio, Reset Crop, another
  action, the window's undo and leaving crop mode end it first
  (`interruptStraightening()`), and the slider's later previews and end
  change nothing until it ends.
- **Rotating.** In crop mode the canvas turns its crop and its lock
  (`rotateCounterclockwise()`, `rotateClockwise()`) and writes. Outside it
  the canvas turns nothing: the model writes `crop.quarterTurn` turned
  through `QuarterTurn.turned(_:)`, over the public cases (the canvas's own
  helpers are internal), and turns its lock when `isSideways` changes;
  `documentDidChange` turns the lock for the window's undo or redo of such a
  turn.
- **What crop mode turns off reads one property each.** The zoom controls
  read `viewerZoom`, never `zoom`: the canvas reports no zoom in crop mode,
  so `zoom` is stale there. Show Original reads `canShowOriginal(isLoaded:)`
  and the White Balance Selector `canSampleGrayPoint(isLoaded:)`, and the
  model refuses both in crop mode too. The histogram and the filter strip read
  `showsHistogram` and `showsFilterStrip`, while `isHistogramVisible` and
  `isFilterStripVisible` keep their state for afterwards.
- **Plain-letter keys** (M, C) go through a local key monitor
  (`HoldKeyMonitor`, `KeyPressMonitor`) while the menu item, if any, only
  shows the key. AppKit offers an unmodified key equivalent to the menu bar
  before the first responder, so the Image menu's Crop would take C from
  text being edited, enabled or not; `KeyPressMonitor` hands the key to the
  window itself then. The monitor guards only the editor's window: a C
  typed in another window of the app reaches the menu bar's Crop. The
  system's Open panel (`.fileImporter`, a sheet run by another process
  under the sandbox) is the one such window with text fields; whether its
  keys pass through this app's menu bar is not verified, since no test may
  type into it. If they do, drop Crop's key equivalent, as a disabled item
  swallows the key as well.
- **Control-Command-I is the inspector's key**, as View > Show Inspector and
  Hide Inspector show it: it hides the inspector, which in crop mode leaves
  crop mode, and shows it with the adjustments. Adjust's tooltip names it
  only outside crop mode, where the key does what Adjust does.
- **The adjustments come back as they were.** Crop mode replaces the
  adjustment inspector with the crop panel, which loses the views' own
  state, so the model keeps what must come back, unobserved: the column's
  scroll offset (`adjustmentsScrollOffset`) and the Color Grading layout
  (`colorGradingMode`), as it keeps the expanded cards and whether the Color
  Grading group is expanded (`isColorGradingExpanded`).
- **Return and Escape** are hidden buttons (`.defaultAction`,
  `.cancelAction`), always present and disabled while they have nothing to
  do, so the keys reach the window then. A window test that leaves and
  enters crop mode again waits for the window to update in between: in
  probes, entering again in the same turn left the buttons unanswered,
  intermittently.
- **Tests.** What the canvas writes per operation is Brightroom's to test
  (`CropCanvasModelTests`, `AppKitCropCanvasTests`,
  `CropCanvasPublicAPITests`). The app tests its routes, gating and writes
  with fake `CanvasCommands` (`CropModelTests`), and the panel, the keys and
  the menu bar's values in a window, with the real canvas where the panel
  follows it and where Command-Z meets an image move still settling, under
  an `UndoManager` the test's window document registers with
  (`CropWindowTests`). SwiftUI draws the aspect ratio menu and the panel's
  buttons out of AppKit's reach, so their actions are tested through the
  model. A test window is never the application's key window, so a key
  sent through `NSApplication.sendEvent(_:)` reaches the local monitors and
  no further.

## The inspector's cards

The inspector follows Lightroom (the cloud app, not Lightroom Classic): three
cards, `AdjustmentSection.light`, `.color` and `.effects`, which are
Lightroom's Light, Color and Effects panels, with Lightroom's English names
and order (the table in `docs/SPECIFICATION.md`, "Adjustments"). Color Grading
is a group inside the Color card, as Lightroom keeps it inside Color. Use
Lightroom's name for a control you add, and leave out what has no counterpart
rather than naming it anew. Brightness and the blur of the whole photo have
no card, as Lightroom has neither; Reset still removes them
(`AdjustmentSection.clearingAll(in:)`). The sliders keep the editor's own
scales and read in percent (or as numbers), not Lightroom's values. Blacks
follows Lightroom's sign, but Highlights and Vignette run from 0 to 100 and
recover or darken to the right, the opposite of Lightroom's sliders, which
recover highlights to the left and darken the edges below 0. Brightroom's
vignette cannot brighten, so matching Lightroom there needs a library
change. GradingKit's Highlights calculation brightens the highlights for a
negative `HighlightsFeature` value (`HighlightsFeature(lightroomAmount:)`
converts Lightroom's amount), which Brightroom's own calculation ignores, so
Lightroom's Highlights slider needs only an editor change; the app's owner
decides its range and direction.

## When Brightroom adds a feature member

`AdjustmentSectionTests`, "Every member of the feature belongs to a section or
to the list of members no section owns", reads `ImageEditorFeature` and its
`Effects` through `Mirror` and fails when a member is neither owned by one of
the three cards (Light, Color or Effects) nor listed in `effectsNoSectionOwns`
or `featureMembersNoSectionOwns`. When a submodule update adds a member:

1. To give it a control, put it in the card Lightroom shows it in: add an
   `Adjustment` case (its slider range, maximum and mapping), an item in that
   section's `items`, the member in its `copyMembers(from:to:)`, and the
   parameter in `section(containing:)`; then cover the mapping in
   `AdjustmentMappingTests`, set the member in the section tests' fixtures,
   and add the control to `docs/SPECIFICATION.md`. `AdjustmentRenderingTests`
   renders every `Adjustment` case: give the new one a value there, add it
   to `calculatedByGradingKit` when GradingKit calculates its feature, and
   list it in `docs/SPECIFICATION.md`, "Rendering".
2. Otherwise, add it to the list of members no section owns, with the reason.
   Reset and the section switches then leave it alone, unless
   `clearingAll(in:)` removes it, as it does brightness and the blur.

`FilterCatalog`'s presets are the app's: a preset's id names its look, so it
never changes once the preset ships.

## Build and test

From the repository root, with the submodules initialized (GradingKit's
repository is private, so its clone needs read access to it) and, for now,
Brightroom's development checkout ("Module rules"):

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
  Run window tests in a logged-in, unlocked session. The rendering tests
  include `AdjustmentRenderingTests`, the only proof in the app that its
  build of GradingKit finds its kernels.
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
   saved window that no longer restores leaves the app with no window. Add
   `-startTool crop` to open the editor in crop mode.
4. Find its window id by its PID with a short Swift script over
   `CGWindowListCopyWindowInfo`, then
   `screencapture -x -o -l <window id> <file>.png`, and look at the PNG.
5. Kill only that PID, and delete the DerivedData.

The feel of the trackpad and the mouse, VoiceOver and Full Keyboard Access
still need a person.
