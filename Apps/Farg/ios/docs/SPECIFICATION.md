# Färg Specification

## Overview

Färg is an iPhone video editor for applying shared color adjustments and a fixed
optional Base LUT and Look LUT recipe to one or more videos. Preview and export
evaluate the same White Balance, Exposure, Tone Curve, Color Mixer, Input
strategy, Base, Look, and temporal recipe. Each clip's Video Input interpretation
participates only in the DaVinci Intermediate strategy and the Shortcuts-only No
Conversion compatibility path.
Preview evaluates that complete recipe at a fixed orientation-aware 1080p
target, while export preserves each source's display resolution. The app uses
its dedicated Färg icon and supports portrait orientation only.
The visible app name remains **Färg**, while Spotlight can also find the app
when a person searches for **Farg** without the diacritic.

## Local storage

Färg and its Shortcuts open the same default container, including when a
Shortcut runs before the editor opens. Its Application Support directory holds
the LUT collections, linked folder bookmarks, default video folder bookmark
and custom preview samples. The first launch uses fresh storage and preferences,
so users select their folders and import their LUTs again.
Each container manages its own export queue and caches its rendered movies
and Shortcut inputs separately. Starting another export clears only that
container's previous export results.

## Privacy

- Färg does not collect or transmit personal data. It has no account system,
  developer-operated server, analytics, advertising, or tracking.
- Videos and LUTs explicitly selected through Photos, Files, or Shortcuts, and
  clips and photos captured with Färg's camera, are processed on device.
  Photos and Files source movies stay in place. App-owned Shortcut
  inputs, camera working copies, and rendered outputs remain inside the local
  app container or cache.
- The Settings screen's **Privacy Policy** row opens the published policy in
  the system browser.

## Onboarding

- On first launch, Färg first introduces LUT-based single and batch editing
  with its large logo and a compact **Start** Liquid Glass capsule. This stage
  does not request system access.
- The welcome stage summarizes the complete workflow: applying user LUTs to one
  clip or a batch; opening videos from Photos, Files, or an external volume;
  continued-processing background export when system scheduling is available;
  Optical Flow motion blur on supported devices for adding smoother motion
  trails to footage captured without an ND filter; and a single-video Shortcuts
  action that applies a fixed color grade and passes its rendered movie to the next
  workflow action.
- The second screen prepares the person for Photos access and explains its
  copy-free video selection and export benefits. **Continue** then
  requests Photo Library read/write authorization. Full and Limited access both
  allow onboarding to complete; the system result is not a requirement to
  enter the app.
- Each stage's primary action is a compact, centered 240 by 44 point Liquid
  Glass capsule rather than a full-width bottom command bar.
- Dismissing the system request with **Don't Allow** still enters the app. The
  Files picker remains fully usable, and selecting a Photos video later
  requests the same access before Färg opens its PhotoKit-backed source.
- Completing onboarding is stored only on the device, so subsequent launches
  open directly on the media-selection home.

## Video selection

- Färg opens on an inline system Photos picker filtered to videos, so the media
  library is immediately available without first opening a separate picker
  presentation. Its trailing navigation-bar actions open Färg's camera (see
  **Camera**) and the system Files picker for one or more movies, including
  movies stored on a connected external volume. The home navigation bar has no title; Settings remains available from
  its leading action. The Photos picker retains its top accessory for system
  search and album switching.
- Settings includes a **Video Import** section where the user can choose or clear
  one default Files folder. Färg stores a security-scoped bookmark for that
  explicitly authorized directory, plus available volume metadata for display
  and diagnostics.
- The Home Files picker and Editor's **Add Videos > Files** picker start in the
  bookmarked directory when it can be resolved. If its external storage is not
  connected or access has been revoked, Files remains usable and opens at its
  normal system-selected location instead.
- The inline picker uses continuous ordered multi-selection. After selecting one
  or more videos, the user explicitly starts a new editing session from the
  floating bottom action.
- Photos movies are opened as PhotoKit-provided `AVAsset` instances instead of
  being exported into Färg's container. This requires Photos read access; under
  Limited Photos access, only assets included in the app's allowed selection
  can be opened without copying. Färg requests the originally captured or
  imported movie rather than Photos' current adjusted version. Photos slow-motion
  ramps, trims, crops, and filters are therefore intentionally ignored; a
  high-frame-rate movie previews at its recorded sample timing with its original
  audio track instead of reproducing Photos' normal/slow/normal presentation.
- Files movies remain at their selected URLs. Färg holds their security-scoped
  access for the complete edit and export lifetime, allowing an external-drive
  movie to be previewed and rendered without first duplicating it on the
  iPhone. Disconnecting or otherwise making the source unavailable causes
  preview or export to fail rather than silently creating a private copy.
- Färg resolves selected sources sequentially and preserves picker order in the
  editor. During this initial work, a blocking HUD temporarily overlays the
  picker and remains visible for at least one second so the state change is
  perceptible. Its presentation and dismissal use a snappy opacity transition
  only; the HUD does not move or resize. Its **Cancel** action stops source
  resolution and restores the picker without discarding the current Photos
  selection. The editor opens in a full-screen cover only after at least one
  selected movie is ready.
- `EditorView` exists only for a nonempty video collection. Its close control
  opens a contextual menu anchored to that control; choosing its destructive
  **Discard Edits** action returns to the inline media picker. Dismissing the
  menu keeps editing. Removing the last video also returns to the picker
  instead of displaying an empty editor state.
- Adding videos to an existing collection uses the trailing **Add Videos** cell
  in the filmstrip. It offers Photos and Files, keeps the current preview
  available, and reports each selected clip's queued or loading state in its
  filmstrip position.
- The **Videos** filmstrip identifies the current preview, lets the user switch
  among clips, and exposes **Delete Video** in each ready clip's context menu.
  Removing the last clip returns to the picker instead of showing an empty
  editor.
- The selected video plays in the editor preview. Switching clips preserves the
  current transport intent: a paused preview remains paused, while an actively
  playing preview continues playback after the new item is ready. White Balance,
  Exposure, Tone Curve, Color Mixer, Input strategy, Base LUT, Look LUT,
  motion-blur, and grain settings remain shared across the collection.
  Stabilization and Video Input remain specific to each clip, so a batch may mix
  independent camera motion and camera/Log encodings.
- The preview uses Färg-owned playback controls instead of the system video
  player interface. Preview audio starts muted. The controls provide play/pause,
  mute/unmute, current time, duration, and a timeline for seeking while keeping
  the video surface available for future editor-specific controls.
- The video surface is centered and fitted to the selected movie's presentation
  aspect ratio. Any remaining letterbox area belongs to the neutral editor
  stage instead of enlarging the video surface beyond the movie.
- Live Preview uses a fixed orientation-aware 1080p processing ceiling:
  1920×1080 for a landscape source, 1080×1920 for a portrait source, and
  1080×1080 for a square source. The display-oriented source is uniformly fitted
  inside that ceiling, never upscaled, and rounded down to hardware-compatible
  even dimensions.
- Preview resolution is independent of Editor bounds, display scale, effect-tab
  layout, and presentation transitions. Changing the visible player size cannot
  change the fixed Preview processing target.
- Simulator and physical-device Live Preview both pull player frames through
  `AVPlayerItemVideoOutput` and present them through one Färg-owned Core Image /
  Metal surface. The renderer retains the latest player frame independently of
  playback. White Balance, Exposure, Tone Curve, Color Mixer, Input strategy,
  Base LUT, Look LUT, and Grain changes
  immediately reevaluate that cached frame while paused, without replacing the
  item or composition, seeking, or moving the playhead.
- On physical devices, Preview prepares one temporal source topology per selected
  movie. Its custom video composition owns display orientation, Stabilization,
  and optional Optical Flow, then emits a display-oriented frame at the fixed
  Preview processing size. That intermediate preserves source numeric channels
  and source color tags without deciding whether they are recorded color or an
  authored camera-Log input. Motion Blur enablement and Stabilization changes
  replace only that temporal composition on the existing player item. Motion
  Blur Strength updates its live temporal parameter. The final Metal surface
  interprets the current source policy and applies the current frame feature,
  preserving the same temporal-then-color order as Export.
- Simulator Live Preview keeps `AVPlayerItem.videoComposition` unset and pulls
  raw decoded frames into that same Metal surface. This compatibility path
  preserves orientation, the fixed 1080p feature extent, Video Input, White
  Balance, Exposure, Tone Curve, Color Mixer, Input strategy, Base LUT, Look
  LUT, Grain, audio, and transport without relying
  on the iOS 27 Simulator's failing video-composition playback graph. Simulator
  does not synthesize unavailable Stabilization analysis or Optical Flow.
- Preview audio mixes with music, podcasts, or other audio already playing
  outside Färg instead of interrupting it.
- The editor navigation bar places its close menu and **Settings** at the
  leading edge as separate Liquid Glass groups. The selected video's
  **Information** action and **Export** sit at the trailing edge as separate
  groups. Export remains disabled while an additional video selection is loading
  or any enabled clip is still analyzing Stabilization or lacks ready analysis.
- **Information** presents the selected video's name and source category, then
  lazily reads duration, display-oriented resolution, nominal frame rate, codec,
  estimated video bitrate, dynamic range, color primaries, transfer function,
  and YCbCr matrix. It does not expose a Files path or Photos identifier.
- A collection containing one video uses the same editing model and layout as
  a larger batch.
- The editing surface follows the system Light or Dark appearance and uses
  semantic background, primary, and secondary styles to express hierarchy.
  The video stage remains neutral black around the fitted movie.
- Editing controls sit below the video. When the editor is wider than it is tall
  and at least 640 points wide, as on an open or half-open iPhone Duo, they move
  to a full-height panel at the trailing side. The video and the **Videos**
  filmstrip then share the leading side, and the bottom tab bar stays in place.
  Folding or unfolding keeps the current video, playback, and tab.
- The editor orders its regions as video player, **Videos** filmstrip, then
  editing controls. **Videos** stays outside the editing controls' vertical
  scroll view while its own filmstrip remains horizontally scrollable.
- Below **Videos**, a fixed bottom tab bar switches the visible editing workflow
  among **Input**, **Look**, **Adjust**, and **Effect**. The bar treats **Input**
  as one editing destination and never represents its active processing
  strategy. The Input panel contains a segmented **DaVinci Intermediate / Base
  LUT** selector; choosing either option changes the mutually exclusive strategy
  while the bottom bar remains on Input. There is no separate activation switch
  and no Editor-visible **No Conversion** state. **DaVinci Intermediate** owns
  the selected video's **Video Input** CST control. **Base LUT** owns the Base
  selector, hides but preserves that per-clip Video Input value, and does not
  evaluate its CST. Its active Base or Look path receives the source numeric
  values through the pre-Look adjustments without an implicit managed input
  conversion.
  **Look** directly presents the independent optional Look LUT selector.
  **Adjust** opens a nested toolbar containing **White Balance**, **Exposure**,
  **Curve**, and **Mixer** while preserving the active adjustment selection.
  **Effect** opens a nested toolbar containing
  **Stabilization**, **Motion Blur**, and **Grain** while preserving the active
  effect selection. Switching controls does not change the current video.
  This visible workflow order does not reorder rendering: Stabilization and
  Motion Blur remain before color processing; the DaVinci strategy optionally
  decodes Video Input while the Base strategy preserves unmanaged source values;
  White Balance, Exposure, Tone Curve, and Color Mixer then precede the selected
  DaVinci encoding or Base LUT and the Look role. Grain remains after Look and
  before final Rec.709 delivery.
  The editor reserves the bar's measured height in both the viewport and the
  scroll content's trailing space. Final controls can therefore move entirely
  above the bar, whose complete footprint prevents touches from reaching
  scrolling controls underneath it.

## Camera

Färg and [Mood](../../../Mood/ios/docs/SPECIFICATION.md) share the camera
screen. Färg uses its own editable Look library and keeps the original clips
for **Edit Clips**. Mood's bundled Looks stay in Mood.

- The home navigation bar's **Record with Camera** action opens a full-screen,
  dark, portrait camera using the back wide camera. The camera opens muted on
  first use and remembers the microphone setting between visits. Muted capture requests only camera access,
  records no audio track, and allows other apps’ music to continue playing.
  The microphone button enables sound between clips and requests microphone
  access when needed. Without camera access it explains the state and offers
  **Open Settings**; without microphone access it records clips without audio.
  A device without a usable camera, such as the Simulator, shows **Camera
  unavailable**.
- Recording is based on Apple Log. Färg selects the largest 30 fps format up to
  3840×2160 that records **Apple Log 2 / Apple Wide Gamut**, falling back to
  **Apple Log / BT.2020**. The camera disables automatic wide-color selection so
  the Log color space is kept. An iPhone without Apple Log records the camera's
  standard color at UHD when available, and its hint says the iPhone can't
  record Apple Log.
- Färg encodes each clip itself as HEVC with an asset writer, because the
  system movie output offers only ProRes for Apple Log formats and iOS 27
  records ProRes only into Pro Video Storage. Apple Log clips use 10-bit
  samples and HEVC Main10 at about 0.2 bits per pixel (about 50 Mbit/s at UHD
  30 fps). Color tags, including the Apple Log transfer function, come from the
  camera's sample buffers. Audio uses the capture output's recommended
  settings. Standard video stabilization is used when the active format
  supports it. If the writer rejects HEVC for the camera format, the shutter
  reports that the clip couldn't be recorded. The UI stays portrait, but
  each clip records the horizon-level orientation the phone is held in.
- The live preview fits the recorded frame inside a 9:16 area. The **LUT
  Preview** control above the shutter shows the current choice. Tap it to expand
  or collapse a horizontal strip with **Original** (native camera preview),
  **Rec.709** (view assist), and the library's **Look LUTs**. Each time the
  strip opens, it uses one ungraded camera still for comparison. If a still
  is unavailable, the names remain selectable. Tapping a choice updates the
  live view and moves the white outline and checkmark without closing the
  strip. The strip explains which assets the current mode and selection save.
  Mode and preview selection are locked while recording, finishing a clip,
  or saving a photo.
- The first visit starts at **Original**. Färg remembers the last selection
  on this device across camera sessions and app launches. A Look is restored
  by library ID using the current recording profile. If it has been deleted,
  moved out of Looks, or can no longer be rendered, Färg clears the saved
  selection, returns to **Original**, and shows an alert.
- Rec.709 and Look previews use the recorded profile as Video Input and
  the editor's DaVinci Wide Gamut / Intermediate pipeline with neutral
  adjustments. Rec.709 applies no Look. A Look uses its editor Input and
  Output boundaries, including numeric delivery for unmanaged outputs.
  Unmanaged Looks carry a warning. Unsupported and Needs Review entries are
  disabled. A live rendering error also resets the preview and shows an alert.
- The graded preview consumes only the latest available frame at up to 30 fps
  on the editor's Full HD or smaller canvas. Frames the display misses are
  discarded independently of recording. The camera applies no temporal
  editing effects.
- The top capsule shows the recording encoding (**Apple Log 2**, **Apple Log**,
  or **Standard**) and switches to a red elapsed-time counter while recording.
- The segmented control above the shutter starts in **Video**. Switching to
  **Photo** keeps the video session, framing and selected preview. Tap the
  white shutter or release Camera Control or a volume button to save a single
  JPEG to Photos at video-frame resolution. The image uses the latest oriented
  camera buffer before preview downsampling, without interface overlays.
  Original keeps ungraded values (including flat Log), Rec.709 uses the view
  assist, and a Look bakes in its grade. No movie or editor clip is created.
  While saving, the shutter shows a spinner and ignores more presses. Success
  shows **Photo saved** for the first photo and a count for subsequent photos.
  An unavailable frame or failed save shows an alert.
- In **Video**, recording runs only while the red shutter is held. Touching down starts a clip,
  and lifting the finger stops it; a system-cancelled touch, such as leaving
  the app, also stops it. Camera Control and the volume buttons behave the same
  way: holding records and releasing stops. Each hold becomes one separate clip.
  Releasing before 0.5 seconds discards the recording as an accidental tap.
  While a released clip is finishing, new presses are ignored. VoiceOver exposes
  the shutter as a **Record** button whose activation starts or stops a clip.
- In **Video**, **Hold to record** appears above the shutter until the first clip exists. The
  leading thumbnail shows the latest clip and the number of clips recorded in
  this camera session.
- Every finished clip is immediately saved to Photos as an original, ungraded
  movie, using add-only Photos access when no broader access exists. If saving
  fails, the camera reports it once per camera session and the clip remains
  available to edit.
- With a **Look LUT**, after saving the original Färg automatically renders a
  second HEVC movie using that clip's preview grade at source display resolution
  with the original timing and audio, if present. **Saving Look video…** appears
  during this work. Changing Looks for the next clip cannot change that render.
  Original and Rec.709 save only the original movie. A failed Look export or
  import leaves the original intact. The camera reports the failure, or
  the home screen receives it if the camera has already closed.
- The trailing **Edit Clips** action closes the camera and opens all clips
  recorded in that camera session, in recording order, as one new editor batch.
  It and the close control are disabled during a photo save and while a clip
  is recording or finishing. **Edit Clips** stays disabled until every clip has
  joined the batch. Only originals enter the batch and clip count. Closing
  the camera or opening the editor does not cancel a pending Look save.
- Camera clips start with their recorded profile as **Video Input** (Apple Log
  2 / Apple Wide Gamut or Apple Log / BT.2020; As Recorded for standard color),
  because Färg authored the recording. The Look active when **Edit Clips**
  is tapped becomes the initial Look for the entire batch. Original and
  Rec.709 open with no Look. The editor keeps its default DaVinci Intermediate
  strategy in all three cases. Information names their source **Camera**.
- Each clip is edited from an app-cache working copy rather than the Photos
  asset. That copy is deleted once the editor, every export that reads it, and
  its Photos saves have released it.
- Closing the camera restores Färg's mixed-playback audio session.

## Shortcuts

- The **Open Video with Color Grade** action accepts **Video**, **Video Input**,
  **Input Conversion**, optional **Base LUT**, and optional **Look LUT** in that
  order. Video Input defaults to **As Recorded** and Input Conversion defaults
  to **No Conversion**.
- Running the action opens Färg and displays the movie in the editor with that
  complete fixed color-grade configuration. Both selected LUTs run at full
  strength.
- The action copies the supplied movie into app-owned cache storage before the
  temporary Shortcuts representation expires.
- A shortcut configured to receive movies in the share sheet can provide a
  Photos-to-Färg entry point.
- The **Apply Color Grade to Video** action runs without presenting the app UI,
  renders the same five-parameter recipe, and returns a QuickTime movie plus a
  post-run dialog describing any Unmanaged handoffs or managed conversions.
- Both Shortcuts actions explicitly start with neutral White Balance, Exposure,
  Tone Curve, and Color Mixer plus disabled motion blur and grain. Color Mixer
  is not exposed as 24 separate Shortcut parameters. An earlier interactive edit
  cannot leak its authored settings into a Shortcut request.
- Shortcuts retains **No Conversion** as a compatibility option. When **Base
  LUT** is selected, the Video Input parameter is retained by the foreground
  editor request but is not evaluated by either action until the user switches
  to **DaVinci Intermediate**; the Base path receives source numeric values
  without that CST.
- An effective no-op—As Recorded, No Conversion, no Base, and no Look—returns
  the cached input movie without recompressing it. Any explicit Video Input is
  an active transform and therefore is not a no-op.
- Shortcuts lists every currently renderable LUT, including LUTs with entirely
  or partially **Unmanaged** boundaries. A previously saved Shortcut revalidates
  its selections when it runs. **Needs Review** and unsupported managed Input or
  Output boundaries fail closed; supported non-Rec.709 Output remains available
  and is converted before Rec.709 delivery.
- On iOS 26, background App Intent runtime is system-bounded, so sufficiently
  long renders may be cancelled. The action's rendering boundary is prepared
  to adopt iOS 27 long-running intent execution when that SDK is used.

## Video Input color

- Every clip starts with **As Recorded**, subtitled **No input color transform**.
  This preserves the existing Core Image source-metadata path and inserts no
  camera Log source decode.
- Färg adds an analytic camera profile only when the camera manufacturer
  publishes a complete numeric recording contract that can be reproduced
  without treating a display LUT as a specification. The required contract is:
  - an analytic inverse transfer function, including every branch, cut point,
    and normalization constant;
  - source-gamut primaries and white point, or an equivalent published RGB/XYZ
    matrix; and
  - the reference code-value and nominal-range normalization used by the
    transfer function.
  A marketing Log name, a downloadable display LUT, or published primaries
  alone is insufficient. Profiles are named as exact transfer/gamut/product
  combinations rather than implying that similarly named encodings are
  interchangeable.
- The supported analytic profiles are grouped by manufacturer in the picker:
  - **Apple**
    - **Apple Log / BT.2020**
    - **Apple Log 2 / Apple Wide Gamut**
  - **ARRI**
    - **ARRI LogC3 / AWG3**, separately for **EI 160, 200, 250, 320, 400, 500,
      640, 800, 1000, 1280, and 1600**
    - **ARRI LogC4 / AWG4**
  - **Blackmagic Design**
    - **Blackmagic Film Gen 5 / Wide Gamut**
  - **Canon**
    - **Canon Log / BT.709** and **Canon Log / Cinema Gamut**
    - **Canon Log 2 / BT.709**, **BT.2020**, and **Cinema Gamut**
    - **Canon Log 3 / BT.709**, **BT.2020**, and **Cinema Gamut**
  - **DJI**
    - **DJI D-Log / D-Gamut (Zenmuse X9)**
  - **Fujifilm**
    - **Fujifilm F-Log / F-Gamut**
    - **Fujifilm F-Log2 / F-Gamut**
    - **Fujifilm F-Log2 C / F-Gamut C**
  - **GoPro**
    - **GoPro GP-Log2 / BT.2020**
  - **Insta360**
    - **Insta360 I-Log (10-bit) / BT.2020**; this does not imply compatibility
      with earlier I-Log implementations for which Insta360 has not published
      the same numeric contract
  - **Leica**
    - **Leica L-Log / BT.2020**; this does not cover the legacy Leica SL (Typ
      601) BT.709 encoding
  - **Nikon**
    - **Nikon N-Log / BT.2020**, for Nikon's published 10-bit contract
  - **Panasonic**
    - **Panasonic V-Log / V-Log L / V-Gamut**; V-Log L uses the same analytic
      transform and differs by its camera capture/clipping range
  - **RED**
    - **RED Log3G10 / REDWideGamutRGB**
  - **Sony**
    - **Sony S-Log3 / S-Gamut3**
    - **Sony S-Log3 / S-Gamut3.Cine**
- In the Editor, an analytic source profile is active only for the **DaVinci
  Intermediate** strategy. Färg uses the selected **Video Input** as the CST
  input, converts camera Log code values to scene-linear source RGB, converts
  source primaries to the extended-linear Display-P3 working space, evaluates
  White Balance, Exposure, Tone Curve, and Color Mixer, then encodes DaVinci
  Wide Gamut / Intermediate before Look. The Shortcuts-only **No Conversion**
  compatibility mode still evaluates an explicitly selected Video Input but
  omits the DaVinci encoding.
- The **Base LUT** strategy preserves the clip's selected Video Input as dormant
  state but does not evaluate it. The temporal source is treated as unmanaged,
  the pre-Look adjustments operate on those numeric values, and the selected
  Base LUT receives them without an implicit CST or encode to its declared
  managed Input. The Base Output contract still defines how a following Look or
  final Rec.709 delivery is bridged.
- The input conversion is scene-referred and includes no OOTF, tone mapping, or
  manufacturer display look. Färg's existing final Rec.709 / Gamma 2.4
  mastering and Core Media 1-1-1 delivery transform materializes the adjusted
  linear result for display. An empty grade therefore restores an explicitly
  interpreted camera Log source to technical display-referred Rec.709 without
  adding a creative Look.
- The profile's published code-value normalization and the media file's actual
  **Video/Full Data Levels metadata** are separate contracts. AVFoundation must
  first expand the stored nominal range correctly; the analytic profile then
  evaluates normalized RGB code values. Video Input does not override, infer, or
  repair incorrect or missing range metadata. A range mismatch can therefore
  change black level and contrast even when the transfer/gamut profile is
  correct.
- All individually imported and linked LUTs in the relevant collection remain visible with **As
  Recorded** and every analytic source profile, including in a mixed-camera
  batch. An Unmanaged LUT remains selectable through disclosed numeric
  handoffs. Needs Review and unsupported managed Input or Output states remain
  unavailable.
- The clip's Video Input and each LUT Input are independent contracts. The
  DaVinci strategy uses Video Input as its CST input and always prepares
  DWG/Intermediate for Look. The alternative Base strategy bypasses Video Input
  and sends the current unmanaged source values directly to Base, even when the
  Base contract documents a managed Input such as Sony S-Log3. It does not
  synthesize an encode to that documented Input.
- The Editor diagnoses the selected video's source interpretation separately
  from the active grade pipeline. A recognized Log transfer identifier left **As
  Recorded**, or an explicit video Input that conflicts with that identifier,
  produces a non-blocking warning. When metadata does not identify an exact
  source space, **As Recorded** also produces a conservative warning when the
  DaVinci strategy or Shortcuts compatibility path first prepares a managed
  input other than Rec.709, including DaVinci Wide Gamut / Intermediate, because
  Färg cannot verify or decode an untagged camera Log. Base strategy does not
  produce this Video Input warning because it deliberately bypasses the CST.
  The warning does not require Video Input and the grade's first managed Input
  to have the same identifier; a correctly selected camera Log source feeding
  a different managed input is valid through the linear-light bridge.
- The **Video Input** control presents the same source warning beside its picker.
  It names detected or conflicting spaces, distinguishes the pipeline's first
  managed Input, and offers a one-tap exact source selection only when metadata
  proves one.
- Exact source evidence is currently limited to recognized Apple Log and Apple
  Log 2 movie-track identifiers. Färg does not guess a source profile from the
  camera model, filename, codec, or generic BT.2020 metadata. Choosing a source
  Input remains an authored edit rather than an automatic import mutation.
- Core Image source color management is disabled for active analytic Video Input
  recipes and active Base-strategy grades. This lets either the inverse-Log
  kernel or Base path receive the source RGB code values. **As Recorded** retains
  automatic source color management in DaVinci and No Conversion recipes.
- Profiles held outside the picker are explicit non-claims, not aliases:
  - generic **ARRI LogC3** is not offered because its published curve is
    EI-specific; only the listed EI 160–1600 parameter sets are included.
    EI values above 1600 are held because their additional shoulder is not
    published as the same complete compact analytic contract.
  - **ARRI WVO LogC4** is a wireless-viewing transport encoding, not a recorded
    camera-Log source profile.
  - **Sony S-Log2** is held until a current complete official analytic source
    contract can be verified. Original S-Log is also held because Sony's
    published source matrix depends on color temperature.
  - **DJI D-Log M**, **D-Log 2**, and **D-Cinelike** are distinct encodings and
    are not inferred from the Zenmuse X9 D-Log specification.
  - **Blackmagic Film Gen 1–4**, legacy **RED** Log encodings, older **GoPro
    GP-Log/Protune Flat**, **Phantom Log**, **OM-Log400**, **Sigma BF L-Log**,
    **Z-Log2**, and **KineLOG3** remain held because the audited official
    material does not close the same analytic transfer/gamut/range contract.
  - Canon DCI-gamut variants remain held until Farg owns an explicit non-D65
    white-point/chromatic-adaptation contract.
  - **HLG** and **PQ** are display/system transfer contracts, **Cineon** is a
    film-scan encoding, and **ACEScct** is a grading intermediate; they are not
    camera-Log input profiles in this catalog.
- Normative primary sources for the analytic catalog are:
  - [Apple AVFoundation resources](https://developer.apple.com/av-foundation/)
    and [AVCaptureColorSpace](https://developer.apple.com/documentation/avfoundation/avcapturecolorspace)
  - ARRI's [LogC3](https://www.arri.com/resource/blob/31918/66f56e6abb6e5b6553929edf9aa7483e/2017-03-alexa-logc-curve-in-vfx-data.pdf)
    and [LogC4](https://www.arri.com/resource/blob/278790/f3318e8c9c65617d8c5ca3f8b3e32051/2023-05-arri-logc4-specification-data.pdf)
    specifications
  - Blackmagic Design's [Blackmagic RAW SDK and bundled Gen 5 technical reference](https://www.blackmagicdesign.com/developer/products/braw/sdk-and-software)
  - Canon's [Log gamma curves](https://downloads.canon.com/nw/learn/white-papers/cinema-eos/white-paper-canon-log-gamma-curves.pdf)
    and [Cinema Gamut](https://gdlp01.c-wss.com/gds/8/0200003438/01/colorgamutinfo-dim1102.pdf)
    white papers
  - DJI's [Zenmuse X9 D-Log / D-Gamut white paper](https://dl.djicdn.com/downloads/DJI_Ronin_4D/X9_D_Log_D_Gamut_Whitepaper_I.pdf)
  - Fujifilm's [F-Log](https://dl.fujifilm-x.com/technical-data/F-Log_DataSheet_E_Ver.1.2.pdf),
    [F-Log2](https://dl.fujifilm-x.com/technical-data/F-Log2_DataSheet_E_Ver.1.1.pdf),
    and [F-Log2 C](https://dl.fujifilm-x.com/technical-data/F-Log2C_DataSheet_E_Ver.1.0.pdf)
    data sheets
  - GoPro Labs' [GP-Log2 Mission 1 specification](https://github.com/gopro/labs/blob/master/docs/log/README.md)
  - Insta360's [10-bit I-Log white paper](https://wassets.insta360.com/common/31f0330509384b7b8ba0a07f4ff4eb13/Insta360_10-bit_I-Log_White_Paper.pdf)
  - Leica's [L-Log Reference Manual 1.6](https://leica-camera.com/sites/default/files/pm-118912-L-Log_Reference_Manual_V1.6.pdf)
  - Nikon's [N-Log specification](https://download.nikonimglib.com/archive3/deHU500g8zYS03Crat379bMLUc33/N-Log_Specification_%28En%2901.pdf)
  - Panasonic's [V-Log / V-Gamut reference manual](https://pro-av.panasonic.net/en/cinema_camera_varicam_eva/support/pdf/VARICAM_V-Log_V-Gamut.pdf)
  - RED's [REDWideGamutRGB / Log3G10 white paper](https://docs.red.com/955-0187/PDF/915-0187%20Rev-C%20%20%20RED%20OPS,%20White%20Paper%20on%20REDWideGamutRGB%20and%20Log3G10.pdf)
  - Sony's [S-Log3 / S-Gamut3 technical summary](https://pro.sony/s3/cms-static-content/uploadfile/06/1237494271406.pdf)
- **AppleLog1 Example** consumes Apple Log code values directly and is not a
  DWG/Intermediate LUT. Like every new LUT, both boundaries initially are
  **Unmanaged**; it can be selected immediately and becomes deterministically
  color-managed after the user assigns its exact Apple Log Input and Rec.709 /
  Gamma 2.4 Output.
- Live Preview and Export share the same feature order: strategy-specific source
  handling → White Balance → Exposure → Tone Curve → Color Mixer →
  DaVinci Intermediate encoding or optional Base LUT → optional Look LUT →
  Grain → final Rec.709 delivery boundary. Editor LUT stills stop at the
  candidate Base or Look stage so they
  remain role-specific comparisons rather than completed output previews.
  LUT still capture requests source-matched dynamic range and includes the
  active strategy inputs and Tone Curve coordinates in its cache identity;
  Base candidates omit the dormant Video Input. Exact code-value preservation by
  `AVAssetImageGenerator` remains an Apple Log / Apple Log 2 real-file device
  verification gate because a `CGImage` cannot retain Log-transfer metadata.
  Leica's internal ProRes video-level mapping likewise remains a real-file
  integration gate; scalar and Metal tests begin from normalized RGB values
  after AVFoundation's nominal-range expansion.

## LUT editing

- New Editor sessions start with **As Recorded**, **DaVinci Intermediate**, **No
  Base LUT**, and **No Look**. These grade choices are session state and are not
  remembered for the next edit. The default DaVinci strategy prepares DaVinci
  Wide Gamut / Intermediate even when Look is empty.
- **Input** offers exactly two mutually exclusive strategies: **DaVinci
  Intermediate** uses **Video Input** as the CST input and fixes the CST output
  to DaVinci Wide Gamut / Intermediate; **Base LUT** bypasses that CST and uses
  the selected Base LUT to prepare the source numeric values for Look. Base is
  evaluated only in Base LUT mode, and its hidden selection remains dormant in
  DaVinci mode. Base LUT mode with neither Base nor Look is a bypass. Look
  remains independently optional after either strategy.
- **No Conversion** remains only in Shortcuts and stored App Intent recipes for
  compatibility. It is not a third Editor strategy and has no activation switch
  in the Input panel. Opening that panel from a compatibility recipe normalizes
  the Editor-visible choice to DaVinci Intermediate.
- Base and Look have separate management collections and candidate lists, backed
  by the same LUT model, validation, color-space contract editor, and renderer.
  Collection membership does not impose a color-space contract. The same source
  file may be imported or linked independently into both collections. Existing
  grades and saved Shortcuts continue resolving their stable LUT IDs after a
  collection move; an active selection outside its current candidate collection
  stays visible in the editor until replaced or cleared. The pipeline retains
  exactly two fixed roles without arbitrary ordering, extra slots, automatic
  suggestions, or intensity controls.
- Every LUT stores independent **Input** and **Output** boundaries. Each boundary
  is either one managed color space or **Unmanaged**. New, legacy, and
  newly linked LUTs begin Unmanaged on both sides; there is no separate Unknown
  or Unclassified LUT state, and Färg does not infer either side from a filename,
  directory, or `.cube` title.
- Every LUT boundary selector keeps **Unmanaged** at the menu root, while every
  managed color space is nested under its **Standard**, camera-manufacturer, or
  **DaVinci** vendor submenu in stable catalog order. Settings presents Input
  and Output independently and saves stable `ColorSpaceDescriptor` identifiers.
- An entirely or partially Unmanaged LUT remains selectable in the Editor and
  available to Preview, LUT stills, Editor Export, and Shortcuts. At every
  handoff where either adjacent side is Unmanaged, Färg passes normalized numeric
  channel values directly, performs no inferred encode or decode, and emits an
  ordered Unmanaged disclosure. This result may differ from the LUT author's
  intended pipeline until the relevant boundary is managed.
- When the final effective LUT Output is Unmanaged, its numeric channels pass
  through Grain, when enabled, to materialization without a final color match.
  Tone Curve and Color Mixer have already been evaluated upstream of Input
  Conversion, Base, and Look. Färg still tags the rendered image or movie as
  Rec.709 for its current SDR delivery container, but does not reinterpret those
  Unmanaged values as linear Display-P3 first. A LUT authored for Apple Log can
  therefore produce a visibly incorrect, denser result when it is placed after
  DaVinci Intermediate; Färg does not silently repair that incompatible
  Unmanaged pairing.
- Adjacent managed boundaries with different color spaces bridge explicitly:
  Färg decodes the previous output to extended-linear Display-P3 and encodes that
  linear result into the next input. Equal managed boundaries pass directly.
- A supported non-Rec.709 Output remains selectable in Editor Preview and
  Export. Färg analytically decodes its numeric values into the linear
  Display-P3 working space, then performs the existing final Rec.709 delivery
  transform; it never merely relabels those pixels as Rec.709.
- The Editor shows an orange color-pipeline diagnostics button in the top-right
  toolbar only while the active path has something to disclose. Its sheet lists
  the source warning and then every managed bridge, Unmanaged handoff, and
  non-Rec.709 final delivery conversion in render order. A source warning names
  the inferred, selected, and pipeline-expected spaces that are known and offers
  the exact inferred Video Input when available. The final conversion adds no
  manufacturer display look, OOTF, or tone mapping. Direct non-Rec.709 file
  delivery is not currently offered.
- Färg treats a managed, authored, or technically normalized Rec.709 result as a
  Gamma 2.4 mastering intent, then materializes Preview, LUT thumbnails, and
  Export through Core Media's Rec.709 delivery color space. This compensates a
  managed final result for standard Apple 1-1-1 playback. A final Unmanaged LUT
  Output instead preserves its numeric channels through that materialization;
  the Rec.709 tag describes the output container without inventing a LUT Output
  encoding.
- Settings exposes **Help > LUT Color Management**. The page explains per-LUT
  Input/Output contracts, non-Rec.709 Output conversion, the final Rec.709
  boundary, and NCLC 1-1-1 export metadata. Its Resolve comparison checklist
  requires a matching final Rec.709 output transform plus Rec.709 Color Space
  and Gamma tags, and identifies 1-2-1 unspecified-transfer output as a
  different delivery contract. The page also separates metadata from pixel
  transforms and directs comparison toward video playback because Photos
  thumbnails can differ from playback.
- Färg bundles no starter LUT and does not automatically install or replenish
  any Base LUT. Fresh libraries start empty. Private copies retained from an
  earlier app version remain usable and are never removed by this change.
- Settings exposes separate **LUT Library > Base LUTs** and **Look LUTs** pages,
  each with **Import LUT Files**, **Link LUT Folder**, **Imported LUTs**, and
  **Linked Folders**. Operations apply to the page's collection. Preview samples
  and color-management help remain shared Settings options.
- Imports without stored collection metadata, including existing starter copies
  and linked roots, appear in Look LUTs. No role is guessed from a filename,
  folder, title, or color-space contract. Touching and holding an imported file
  or linked root offers **Move to Base LUTs** or **Move to Look LUTs**. Moving a
  root moves its whole synchronized hierarchy and changes the destination of
  future additions. IDs, private bytes, and color-space contracts are preserved.
- New copies use separate Base and Look subdirectories in Application Support.
  Existing file references remain valid; organizational moves do not rewrite
  payloads. The metadata and all folder memberships persist in one atomic index.
- Each editor selector and each Shortcuts LUT options provider offers its own
  collection. Both continue using the same renderability checks and shared
  full-strength LUT processing.
- The LUT library imports `.cube`, `.png`, `.jpg`, and `.jpeg` LUT files from
  Files and stores private copies in Application Support.
- An image LUT (`.png`, `.jpg`, or `.jpeg`) is read as the pixel values it
  stores. An embedded color profile, such as Display P3, does not convert those
  values, so the LUT applies the same numbers a `.cube` file with that table
  would.
- Each app-owned LUT copy has a SHA-256 content identity. A saved color-space
  contract is valid only for the exact digest it was confirmed against.
- LUT display names use the source file name without its extension. Embedded
  `.cube` `TITLE` metadata is not used because authoring tools commonly write
  the same generic title into multiple LUT files.
- The LUT library can link a Files folder selected by the user. Färg remembers
  the authorized folder, scans it recursively while the app is
  active, and detects supported LUTs added, updated, or removed below it.
- Linked-folder changes are synchronized automatically. Added and updated LUTs
  are validated before Färg replaces the app-owned copies used for
  preview and export; removing a source LUT removes only its synchronized copy.
- **Link LUT Folder** and subsequent synchronization skip `.cube` files with
  a 1D LUT declaration, so supported LUTs in the same folder continue to sync
  in either Base or Look. A folder containing only 1D LUTs remains linked with
  no imported LUTs. If a previously synchronized source becomes a 1D LUT, its
  old app-owned copy is removed. Source files are never modified. Other file
  access and validation failures continue to report a synchronization error;
  individual file imports still reject unsupported 1D LUTs.
- Folder scans continue to use file size and modification date as a lightweight
  diff. Färg hashes only copied change candidates: identical bytes preserve the
  existing contract. Changed bytes clear a LUT that had any managed boundary and
  mark it **Needs Review**. An entirely Unmanaged LUT makes no digest-bound color
  claim, so changed bytes remain immediately renderable as Unmanaged. Rename or
  move remains remove plus add, so the new path begins Unmanaged.
- While a large folder is synchronizing, its row reports the active phase and
  completed file count instead of remaining at an indeterminate waiting state.
- Linked LUTs preserve their Files directory hierarchy in the LUT library and
  identify their linked folder path in the editor's preview-backed selector.
  Directories without supported LUTs are not shown in Settings.
- In each editor LUT selector, linked folders appear as navigable folder items
  alongside **No Base** or **No Look** and individually imported LUTs. Opening a folder shows
  its direct LUTs and child folders, rebuilding the open level from the latest
  synchronized hierarchy when its contents change. The Base selector's Back
  control returns to the parent directory without flattening the Files hierarchy.
- The Look selector shows the current folder as a path in its header, such as
  **Look > Film Pack > Day**. Touching an ancestor returns to it, so there is no
  Back control. When the path does not fit, the hidden levels become **…**, which
  leads one level up.
  - **No Look** stays fixed at the leading edge. Child folders come first in the
    scrolling row, then the folder's own LUTs. Names use up to two lines.
  - A folder shows previews of its first four selectable LUTs, including LUTs in
    its child folders, and its LUT count. A folder that contains the selected
    Look shows that LUT's name instead of the count.
  - Look opens in the selected LUT's folder with that LUT in view. Selecting
    **No Look** keeps the current folder open. If the open folder disappears from
    Files, the selector shows its nearest remaining parent.
  - **Show all LUTs** expands the panel into a scrolling grid of the current
    folder and everything below it, with one section per folder. The filmstrip
    is hidden while the video stays visible above the grid. **Close list** returns
    to the selected LUT's folder, or to the current folder with **No Look**.
  - Beside the video, Look always shows this grid, together with the filmstrip
    and without the two list buttons. It opens with the whole library, scrolled
    to the selected LUT. Folding returns to the row in that LUT's folder.
  - In the grid, touching a subfolder's section title narrows the grid to that
    folder. The path in the header leads back.
  - The info button explains what Look does and what **Unmanaged** means.
  - With no Look LUTs, the selector explains how to add them and offers **Open
    LUT Library**, which opens Settings.
  - The row and grid use the width and height available, so the same selector
    works on iPhone and on iPhone Duo closed, half open, and open.
- The editor keeps each currently selected Base or Look visible when the
  selection changes, including selections supplied by Shortcuts or linked
  folders.
- Unmanaged LUTs stay visible and selectable in each hierarchy, carry an
  **Unmanaged** or **Unmanaged Handoff** subtitle, and render without inferred
  transforms. Base LUTs also carry an orange warning badge. Needs Review and unsupported managed
  Input or Output LUTs remain disabled. A supported non-Rec.709 Output is enabled
  and carries a **Final Rec.709 Transform** subtitle. If sync invalidates a
  selected Base or Look, only that selection is cleared; recipe creation also
  revalidates every active LUT contract and fails closed against a stale active
  selection. A hidden Base selection does not enter the recipe outside Base LUT
  conversion mode.
- Touching and holding any LUT tile in the editor opens a context menu for that
  exact LUT. Its action manages an Unmanaged contract, reviews changed bytes,
  changes an unsupported boundary, or edits a Ready contract by presenting the
  existing Input/Output editor without leaving Editor. In the Look selector, the
  menu also shows a larger preview and the LUT's full name. Needs Review and
  unsupported LUTs remain unavailable for selection while this context action
  stays available.
  Saving refreshes the tile from the library's current digest-bound contract;
  cancelling leaves it unchanged. **No Base** and **No Look** have no contract
  action.
- Unlinking a folder stops future synchronization but preserves its current LUT
  copies as regular imported LUTs in the same collection. A folder linked into
  both collections has independent links and private copies; unlinking or
  moving one does not modify the other.
- LUTs imported individually from Files can be deleted from the LUT library.
  Linked LUTs are managed by changing their source folder.
- The editor applies both selected LUTs at full intensity and exposes no
  per-role intensity control.
- Every LUT choice in the editor includes a still preview. Färg captures the
  source video's first frame on load and refreshes that still when playback
  stops or a paused scrub settles. It does not evaluate every LUT continuously
  while the video is playing. Editor stills evaluate the current White Balance,
  Exposure, Tone Curve, and Color Mixer before the fixed grade. A Base candidate
  then stops after that candidate Base and excludes the selected Look. A Look
  candidate retains the active Input strategy and selected Base, then evaluates
  that candidate Look. Base candidates ignore the stored Video Input and use the
  same unmanaged source-value path as live Preview and Export. The two strips
  therefore preview the exact semantic role being chosen and intentionally omit
  downstream Grain.
- Settings includes a built-in **Technical Color Chart** and lets the user add
  multiple sample images from Photos. The built-in sample is ordinary
  display-referred sRGB imagery made from Farg-owned SwiftUI rectangles,
  gradients, and labels, then rasterized for the same LUT preview pipeline. It
  includes neutral steps, saturated and natural-color patches, continuous
  luminance and hue ramps, and skin-tone patches so the LUT's visible response
  can be compared without treating the chart as Camera Log footage.
- Each custom sample is copied into Application Support, normalized to a
  bounded JPEG, and given a required user-authored name. Its optional **Camera
  Log Input** can be selected from Farg's verified analytic Camera Log catalog.
  **Unknown** means no Camera Log interpretation has been verified or applied.
  Normal image decoding may still honor embedded ICC metadata, but that metadata
  is not presented as a verified Camera Log input. An explicitly persisted
  Camera Log that is no longer supported fails closed instead of becoming
  Unknown.
- Settings presents preview samples in a horizontally scrolling strip. Scrolling
  only browses the strip; tapping a sample selects it as the common input for
  the LUT previews below. The built-in chart displays **sRGB** beneath its label;
  a custom sample displays its selected Camera Log Input or **Unknown**.
  An Add Sample tile stays at the trailing end, while each custom sample exposes
  Edit and Delete through its context menu.
- The active Settings sample is applied to every LUT under identical input
  conditions. Each LUT row uses a compact 112 x 70-point preview beside its
  name, format, dimension, and contract status. A Ready LUT uses its managed
  Input and Output boundary. An Unmanaged LUT uses the same orange warning badge
  and **Input/Output Unmanaged** wording as its Editor tile, but applies its cube
  directly to the sample's stored pixel values, ignoring both the sample Camera
  Log interpretation and LUT color-space transforms for this Settings thumbnail
  only. Needs Review and unsupported rows remain unavailable and show the source
  beneath a compact status overlay. Custom sample names and Camera Log Inputs
  can be edited, and their app-owned copies can be deleted, without changing the
  LUT library.

## White Balance

- White Balance is a shared part of the current video collection's recipe. Its
  **Temperature** and **Tint** controls appear together under **Adjust > White
  Balance** and represent relative creative corrections rather than absolute
  capture metadata. Each title sits beside its Slider in a shared Grid; the two
  Slider tracks therefore have identical horizontal bounds. Cool/Warm and
  Green/Magenta remain directly below their corresponding tracks, with each
  current value centered between its endpoint labels.
- Temperature covers -3000 through +3000 K in 50 K increments. Negative values
  are cooler and positive values are warmer. Tint covers -100 through +100 in
  increments of 1; negative values move toward green and positive values move
  toward magenta.
- Both axes use Färg's custom color-adjustment slider. Temperature renders a
  fixed cool-blue to neutral-gray to warm-amber track, while Tint renders green
  through neutral gray to magenta. The control shows separate neutral and
  current markers, retains quantized relative dragging and endpoint rubber-band
  behavior, and uses the shared accepted-pan, speed-texture, and normal-release
  haptic lifecycle. A vertical gesture rejected for Editor scrolling produces
  no slider feedback.
- New sessions start with both axes at zero. The White Balance **Reset** returns
  Temperature and Tint to zero without changing Exposure.
- Brightroom evaluates both axes as one `CITemperatureAndTint` white-point
  transformation. White Balance is applied after optional Optical Flow motion
  blur and before Exposure, Tone Curve, Color Mixer, the selected Input
  strategy's DaVinci encoding or Base LUT, and Look.
- White Balance changes update the live frame feature without replacing the
  Preview composition, player item, or playhead.
- Editor LUT stills include both White Balance axes in their request identity
  and cache key. DaVinci candidates also include the clip's Video Input; Base
  candidates deliberately ignore it. An empty-grade DaVinci still applies
  analytic source decode, White Balance, Exposure, Tone Curve, and Color Mixer
  plus DaVinci preparation and final Rec.709 delivery, without adding either
  LUT; obsolete results are discarded after any active input changes.
- Preview and export evaluate the same White Balance feature in the same
  feature order. Neutral White Balance is left out of the frame feature.

## Exposure

- Exposure is a shared part of the current video collection's recipe. Its
  control appears under **Adjust > Exposure** and is authored in EV.
- The slider covers -2.0 through +2.0 EV in 0.1 EV increments. New sessions
  start at 0.0 EV, and **Reset** returns the adjustment to 0.0 EV.
- Exposure uses the same custom color-adjustment interaction as White Balance
  and Color Mixer, with a fixed dark-to-middle-gray-to-near-white gradient and
  separate neutral/current markers. Its accepted horizontal pan produces the
  shared start, speed-following movement texture, and normal-release haptics;
  vertical scroll intent is rejected without slider feedback.
- Exposure is applied after optional Optical Flow motion blur and White Balance,
  and before Tone Curve and the fixed grade stages. It therefore changes the
  Tone Curve input and both selected LUTs' input and color response rather than
  only brightening the final display-referred result.
- Exposure changes update the live frame feature without replacing the
  Preview composition, player item, or playhead.
- Editor LUT stills apply the current Exposure, Tone Curve, and Color Mixer
  before every grade candidate. An empty-grade still applies all three without
  adding a LUT, so every visible choice matches the same authored input
  conditions. Obsolete still results are discarded, and a short debounce
  prevents slider ticks from starting redundant work.
- Preview and export evaluate the same Exposure node in the same feature order.

## Tone Curve

- **Adjust > Curve** presents the **YRGB** editor supplied by Farg-local
  `ToneCurveUI`. It owns touch interaction and point identities over the
  renderer-independent curve values supplied by `BrightroomParametric` and
  explicitly depends on Shared `MuDesignSystem`. Brightroom owns curve
  evaluation and rendering; Färg owns source interpretation, placement in its
  grade pipeline, and preview lifecycle. Tone Curve is shared across the
  current video collection.
- **Y**, **R**, **G**, and **B** remain independently stored curves and each
  starts as a neutral diagonal. The chain-link control starts enabled, so the
  default contrast workflow edits all four together. Turning Link off edits
  only the selected channel; changing the Link state never copies or discards
  existing curve values by itself.
- Every channel uses normalized **Input** and **Output** coordinates from 0 to 1.
  Its lower and upper endpoints are non-removable but move on both axes through
  the same relative trackpad gesture as interior points. Every point stays
  ordered, preserves minimum horizontal spacing, and cannot cross its neighbor.
- Tapping a dot handle activates it without changing its coordinates.
  Touching and holding an interior handle presents a context menu with a
  destructive **Delete Point** action. Endpoints remain protected from deletion
  and expose no destructive context-menu action.
- Once a point is active, the complete chart acts as a reduced-gain relative
  trackpad. Crossing the drag recognition threshold starts tracking without
  moving the point; subsequent translation is scaled to **80%** on both axes
  before it offsets the point, regardless of where the drag starts inside the
  chart.
- The chart's tactile lifecycle follows Tinycurve Doodle independently of curve
  authoring. A light transient fires immediately at one-finger touch-down;
  continuous texture begins only when movement crosses the existing 6-point
  threshold and follows local finger speed; a second transient marks normal
  lift. A stationary touch receives only the two boundary taps and never moves
  a point. Cancellation or view removal stops feedback without the release tap,
  and unsupported hardware including Simulator silently no-ops.
- The chart always draws all four shape-preserving YRGB curves. The active
  channel is fully opaque, while the other three curves remain visible at 50%
  opacity. Only the active channel displays handles and accepts editing.
- While Link is enabled, insertion gives the corresponding point one shared
  identity in Y/R/G/B, and movement applies the same normalized delta from each
  curve's own starting coordinate. These identities belong to the editor and
  are kept with the collection's curves, so links survive leaving and
  reopening **Adjust > Curve**; rendering never reads them. Deletion removes
  that shared point from all linked curves. If a point was created while
  unlinked, its counterparts are created transactionally only when a linked
  edit actually moves it; merely enabling Link does not alter any curve.
- Touching and holding the active curve inserts and selects an interior point.
  Its horizontal press location chooses Input, while Output is projected onto
  each affected curve so the new point starts on its visible line. Compact dot
  handles keep control points directly selectable without a separate point list.
- Visible Input/Output steppers and their 1%/5% selector are removed. The chart
  explains Link state, drag, line-hold insertion, and point-hold deletion next
  to the surface. **Reset** restores all four curves while Link is enabled and
  only the selected curve while Link is disabled.
- Färg evaluates Tone Curve on unpremultiplied straight RGB after White Balance
  and Exposure. In the DaVinci and Shortcuts-only No Conversion paths, an
  explicitly selected camera Log input is decoded to extended-linear Display-P3
  first. In Base mode, the stored Video Input CST is dormant, so Tone Curve and
  Color Mixer instead receive unmanaged source numeric values. Color Mixer
  evaluates immediately after Tone Curve and before the selected Input
  strategy's DaVinci encoding or Base LUT and before Look. The canonical
  shape-preserving cubic spline is shared by the editor and renderer.
- Moving the lower or upper endpoint inward makes it an input clipping
  threshold. The curve remains horizontal from that endpoint to normalized
  Input 0 or 1, and all further negative or super-white inputs on that side
  keep the endpoint's Output. An endpoint that remains at Input 0 or 1 instead
  keeps its spline-tangent extrapolation for extended-range working values.
- The normalized curve domain uses a scene-linear stop shaper. Input `0` is
  scene-linear black, `0.5` is 18% gray, and `1` is seven stops above 18% gray;
  the complete normalized interval spans -7 through +7 stops. A linear toe and
  endpoint-tangent extrapolation preserve finite negative and extended-range
  working values unless horizontal endpoint movement explicitly clips them.
- Färg computes the original straight-RGB **Y** using Display-P3 luminance
  coefficients `(0.2289745641, 0.6917385218, 0.0792869141)`, then evaluates the
  **R**, **G**, and **B** component curves independently. It computes the
  curved RGB luminance and adds `fY(inputY) - curvedY` equally to the three
  components. With neutral Y this preserves the original luminance through
  RGB-only color corrections; with active Y, that curve defines the final
  luminance. Identical linked YRGB curves therefore affect a neutral input once
  instead of being composed serially as `f(f(x))`.
- The renderer compiles the authored coordinates into an immutable 4,096-sample
  Float32 table per channel when the frame feature changes and reuses that
  plan for frame evaluation. The editor's point identities are not
  render-significant. A neutral curve, or a curve with any number of points
  that all remain mathematically diagonal, is an exact node, table, and
  cache-identity bypass.
- Live Preview on Simulator and physical devices updates the active frame
  feature in the shared Metal renderer without replacing the player item,
  composition, or playhead. A paused Preview immediately redraws its cached
  current frame with the new Tone Curve.
- One-video, batch, and background-eligible exports snapshot and evaluate the
  same shared Tone Curve as Preview. Tone Curve does not by itself make an
  export foreground-only; Motion Blur retains that restriction.
- Editor LUT stills evaluate Tone Curve and include its render-significant
  coordinates in request, stale-result, and cache identity. Their same identity
  also includes the normalized Color Mixer parameters. Empty Base or Look
  candidates apply both adjustments without adding that LUT role. Settings LUT
  sample previews continue to use neutral Tone Curve and Color Mixer values and
  do not inherit the editor's adjustments.

## Color Mixer

- **Adjust > Mixer** authors one shared Color Mixer for the current video
  collection. It is evaluated immediately after Tone Curve in Färg's
  working operations, before the selected Input strategy's DaVinci encoding or
  Base LUT, Look, and Grain. Base mode keeps this path numerically unmanaged
  because it does not evaluate Video Input.
- The mixer has eight fixed cyclic bands: **Red**, **Orange**, **Yellow**,
  **Green**, **Aqua**, **Blue**, **Purple**, and **Magenta**. Selecting a swatch
  exposes that band's independent **Hue**, **Saturation**, and **Luminance**
  values. Edited bands retain a compact indicator, and **Reset** returns all 24
  values to zero without changing the grade or Grain.
- Färg uses Brightroom's `ColorMixerFeature`, the standard OKLCh mixer, for
  Preview, Export, and LUT candidates. The feature has no algorithm selector:
  its authored bands alone decide feature equality and the preview cache
  identity (`ColorMixerFeature.RenderKey`). The existing controls remain
  unchanged, with no algorithm selector or Adobe Lightroom compatibility mode.
- The compact editor is arranged as `[Colors, Hue, Saturation, Luminance]`: a
  two-column by four-row color palette followed by three aligned vertical
  sliders. Every vertical value increases upward from -100 at the bottom to
  +100 at the top in steps of 1. Hue shows the adjacent band colors,
  Saturation runs from desaturated to vivid, and Luminance runs from black
  through the selected band to white.
- Each slider uses a one-finger UIKit pan recognizer through SwiftUI gesture
  representation. A vertical slider gets the initial direction decision when
  it shares the Editor's vertical scroll axis, so one drag cannot both edit and
  scroll. The palette, spacing, and surrounding content remain available for
  scrolling.
- After the pan is accepted as slider intent, a light haptic marks the start,
  continuous texture follows primary-axis finger speed during movement, and a
  second light haptic marks normal release. Rejected scroll intent produces no
  slider feedback, while cancellation stops the texture without a release tap.
  Unsupported hardware, including Simulator, remains a silent no-op.
- Direct manipulation remains under the finger without a tracking-state
  animation. Release projects UIKit velocity for only 12 ms and caps the added
  travel at 3.5% of the slider length. Pulling past either endpoint keeps the
  authored value clamped while the track rubber-bands by at most 10 points,
  then returns with a highly damped spring. Reduce Motion disables momentum and
  animated rebound.
- Rendering uses the extended-linear Display-P3 matrices to convert the current
  straight RGB numbers into OKLCh, blends only the two adjacent band adjustments
  from the pixel's original hue, and applies the three authored axes in one
  Brightroom-owned Metal Core Image pass. In the DaVinci and Shortcuts-only No
  Conversion paths, an active camera Log input has already been decoded into
  that working space. In Base mode, the same math intentionally operates on
  unmanaged source numeric values before Base; it does not assert that those
  values are colorimetrically Display-P3. Achromatic pixels remain unchanged,
  alpha is preserved, and extended values are not gamut-clipped by the mixer.
- A fully neutral mixer is an exact image and Metal-pass bypass. An active
  mixer updates the current frame feature, so a paused Live Preview
  redraws its cached frame without replacing the player item, composition, or
  playhead. One-video and batch exports snapshot the same adjustment and feature
  order. Base and Look candidate stills include the same upstream Mixer and stop
  after their candidate LUT role, before Grain.

## Stabilization

- Stabilization is an optional per-video part of the recipe. Its enable switch,
  analysis status, and **Strength** control appear under **Effect >
  Stabilization**. A mixed batch may enable it with a different Strength for
  each clip.
- Enabling the effect analyzes the selected source on device. The control shows
  determinate progress when frame-count metadata is available, keeps the
  existing Preview visible until a complete plan is ready, and exposes **Try
  Again** after a failure. While analysis is pending or failed, changes to other
  effects continue rendering without Stabilization; the visible analysis state
  makes that temporary omission explicit. It never marks an unanalyzed clip
  ready.
- Analysis decodes the primary video track in display orientation at a bounded
  working size whose longest dimension is at most 960 pixels. It retains every
  authored sample presentation timestamp, including high- and variable-frame-
  rate timing, while storing normalized global camera motion independently of
  Preview or Export resolution. Färg's standard VideoToolbox motion-estimation
  session enables multi-pass search as a quality-first offline-analysis policy.
- The initial backend fits one global similarity transform per adjacent frame
  pair: translation, rotation, and uniform scale. Tracking loss starts a new
  independent camera path. This contract does not claim rolling-shutter,
  perspective, local-mesh, or gyroscope-assisted correction.
- Each continuous path is optimized independently in authored presentation-time
  space. A bidirectional confidence-weighted constant-velocity state-space model
  uses the actual source timing to preserve deliberate low-frequency camera
  motion while reducing high-frequency translation, rotation, and uniform-scale
  jitter. Samples on opposite sides of a path boundary never influence one
  another.
- **Strength** runs from 0% through 100% and is the requested correction target.
  Changing it rebuilds only the optimized camera path and automatic-crop plan
  from the clip's cached analysis; it does not rerun VideoToolbox. Preview
  resolves that CPU work outside the UI actor, cancels obsolete edits, and
  installs only the latest completed generation while retaining the existing
  frame. That
  last-good surface remains playable, but Export stays disabled until the
  selected Preview confirms that the latest authored recipe generation is
  installed. Zero is an exact render bypass with no automatic crop or extra
  pre-temporal frame materialization. Turning the effect off cancels analysis
  still in flight, while completed in-session analysis remains reusable if the
  same clip is enabled again.
- Automatic crop uses one conservative zoom per continuous camera-path segment,
  is capped at 1.25×, and reserves a two-source-pixel reconstruction margin.
  Färg first proves the requested Strength against every render time in that
  segment. If it cannot avoid uncovered pixels within the cap, the app selects
  the highest lower Strength that passes the same proof in 1% steps, keeps that
  Strength constant for the complete segment, and reports the lowest applied
  value below the slider. The control distinguishes exact 0% bypass, a requested
  target awaiting installation, a fully applied target, and an attenuated
  result. It never exceeds 1.25× or exports black borders. The low-level module's
  strict planner remains available and still fails instead of attenuating
  Strength when explicitly requested.
- Preview and Export consume the same immutable source analysis and authored
  settings. Preview evaluates the correction at its fixed orientation-aware
  1080p target; Export evaluates it at source display resolution. The plan is
  sampled on the original source timeline even though the prepared composition
  itself begins at time zero.
- Stabilization is applied independently to each temporal input before Motion
  Blur blends previous, current, and next frames. Strategy-specific source
  handling, White Balance, Exposure, Tone Curve, Color Mixer, DaVinci encoding
  or Base LUT, Look, and Grain remain after both motion effects in that order.
- The iOS Simulator reports Stabilization as unavailable before attempting to
  create a VideoToolbox motion-estimation session. A physical-device session or
  analysis failure is shown in the control and can be retried. Export remains
  blocked until every enabled clip has ready source-matched analysis and never
  silently bypasses an enabled effect.

## Optical Flow motion blur

- Motion blur is an optional shared part of the current video collection's
  recipe. Its enable switch and Strength control appear under **Effect > Motion
  Blur**.
- Färg prepares previous, current, and next source frames and sends them to the
  iOS 26 VideoToolbox motion-blur processor with internal Optical Flow
  calculation enabled. It does not substitute a simple frame blend.
- Motion-blur rendering samples those frames at equal temporal offsets and
  normalizes variable-frame-rate input to its nominal fixed cadence. This keeps
  the timestamps supplied to Optical Flow truthful; the movie duration and
  copied audio timing do not change.
- Motion blur consumes Stabilization-corrected temporal inputs when both effects
  are enabled, then runs before strategy-specific source handling, White
  Balance, Exposure, Tone Curve, Color Mixer, DaVinci encoding or Base LUT,
  Look, and Grain, matching a temporal capture stage followed by color
  processing.
- Decoded source color is preserved through the temporal stage. A final managed
  LUT Output is decoded before the Rec.709 delivery transform; a final Unmanaged
  Output passes numeric values directly with a disclosure, and an empty grade
  proceeds directly from the adjusted linear working result. The
  composition must not convert an Apple Log or wide-gamut source to Rec.709
  before the fixed grade evaluates it.
- Preview and export use the same temporal samples, ordering, and `Strength`
  value. Preview runs Optical Flow at its fixed orientation-aware 1080p working
  resolution; export runs at the source display resolution. `Strength` follows
  VideoToolbox's 1–100 range; Färg does not present it as a shutter angle
  because Apple defines no physical angle conversion.
- Disabled Motion Blur is Preview's semantic strength zero: it keeps the
  prepared temporal source but requests only the current track, bypassing
  VideoToolbox and its previous/next working buffers. Literal zero is never
  passed to VideoToolbox because its documented range begins at one. Export
  uses the same custom-compositor current-frame path when Motion Blur is
  disabled so its color processing does not change with the enable switch.
- Realtime preview bounds temporal work to one rendering frame and the newest
  queued frame. If Optical Flow cannot match playback cadence, an obsolete
  queued preview frame is cancelled instead of retaining its three decoded
  source frames indefinitely. Offline export never drops a requested frame.
- Encoded source size, display-oriented size, VideoToolbox working size, and
  composition output size are separate geometry contracts. Metadata-rotated
  portrait movies and physically portrait-encoded movies therefore produce the
  same upright Preview without treating display width and processor width as
  interchangeable.
- When fixed-1080p fitting or portrait canonicalization is required, Preview
  transforms all three temporal source buffers into bounded, IOSurface-backed
  pools before Optical Flow. A source-sized buffer that already matches the
  processor geometry is passed through directly. Pool allocation is capped and
  the VideoToolbox session plus both pools are flushed when the render context,
  source, target, or owner changes.
- The effect is available only when
  `VTMotionBlurConfiguration.isSupported` is true. Simulator shows the control
  as unavailable, and a preparation failure is reported rather than silently
  exporting without the effect.
- VideoToolbox accepts a working frame up to 4096×2160 on iOS. Preview checks
  this limit after fixed-1080p downsampling. A source-resolution physical
  portrait export such as 2160×3840 is rotated only inside the processor to
  3840×2160 and restored to 2160×3840 for output. A working frame that does not
  fit the limit in either orientation fails with an explicit message.
- LUT still thumbnails remain single-frame previews and do not attempt to
  display motion blur.

## Film grain

- Grain is an optional shared part of the current video collection's recipe.
  Its enable switch and the **Intensity** and **Size** controls appear under
  **Effect > Grain**.
- Grain is rendered by a custom Metal Core Image kernel from deterministic
  band-limited value noise, producing round organic clumps rather than
  per-pixel digital noise. Each output frame samples a different noise region
  derived from its frame time, so the texture animates during playback while
  the same frame time renders identical grain in preview and export.
- The grain follows a negative-film luminance response: it peaks just below
  middle gray, rolls off through the toe and shoulder, and leaves pure black
  and pure white clean. It is composited additively in gamma-encoded space and
  carries a subtle per-channel decorrelation so color footage shows organic
  dye-layer texture instead of purely monochrome speckle.
- Grain is applied after Tone Curve, Color Mixer, the selected Input strategy,
  and Look, modeling a post-grade film-emulation stage; Optical Flow motion blur,
  when enabled, runs before all of them.
- Grain is a Färg-owned Brightroom image effect. Its authored parameters
  live in the same ordered frame feature as Tone Curve and the grade, while the
  current frame's presentation time arrives separately as a render-time input.
  Turning Grain off leaves it out of the frame feature and keeps Intensity and
  Size for when it is turned on again.
- **Intensity** (1–100) controls the grain contrast. **Size** (1–100) controls
  the grain pitch relative to the output height, so the fixed-1080p preview and
  the source-resolution export show the same texture scale.
- Grain has no device-support requirement and remains available in Simulator.
  It does not change export background eligibility; only Motion Blur restricts
  an export to the foreground.
- LUT still thumbnails remain single-frame previews and do not attempt to
  display grain.

## Export

- The top-right **Export** action snapshots the shared parametric recipe,
  including Tone Curve and Color Mixer, and motion-blur recipe plus each clip's
  Stabilization analysis and settings, then renders every video in picker order.
  Each input becomes a separate HEVC QuickTime movie; batch export never joins
  videos together.
- Every output uses its own source video's render resolution and average video
  bitrate as the encoder target. Audio tracks are preserved. Exports without
  Motion Blur preserve source frame timing; motion-blur exports use the nominal
  fixed cadence described above. Because HEVC bitrate is an average target, a
  completed file's measured bitrate can vary slightly with its content.
- Each QuickTime output preserves writable static movie and primary-video-track
  metadata from the source. Metadata whose meaning depends on omitted companion
  media (such as Live Photo or Cinematic relationships) and source orientation
  hints are excluded because Färg writes a flattened, orientation-correct movie.
  Timecode tracks and timed metadata tracks are not copied.
- Färg writes one movie-level full-frame-rate playback intent with value `1`.
  This asks players to present high-frame-rate exports at their authored sample
  timing instead of inferring slow motion; it does not replace or retime the
  actual video timestamps.
- An export with an active color grade or an explicit analytic Video Input carries
  Rec.709 primaries, transfer, and matrix metadata from the video-composition
  output through the asset reader and HEVC writer as NCLC 1-1-1. The output
  contract is determined by the authored render recipe rather than copied from
  the source movie. When the final managed LUT Output is not Rec.709, Färg first
  decodes it to the linear working space; the following Core Media delivery
  transform changes the materialized pixel values, not only these tags. When the
  final LUT Output is Unmanaged, the same 1-1-1 metadata is written but the
  Unmanaged numeric channels are not color-matched before encoding.
- Before a rendered video sample reaches the HEVC writer, its format dimensions
  must exactly match the composition's source-resolution encoder dimensions.
  A portrait geometry mismatch fails at this boundary with expected and actual
  sizes instead of surfacing later as an opaque writer failure.
- Before export, the editor identifies the number of separate outputs and warns
  how many HDR inputs will be rendered to SDR.
- The export sheet keeps every video in a picker-ordered list from start to
  finish. Each stable row reports its own waiting, rendering, Photos-saving,
  exported, failed, cancelling, or cancelled state and exposes the actions
  appropriate to that video. A compact header retains aggregate progress.
- Actual video rendering is admitted through one process-wide resource gate.
  Its current capacity is one, so encoding remains serial and bounds peak GPU
  and memory use. The job and UI model do not depend on that value, allowing a
  measured future policy to admit more than one render without restructuring
  export sessions.
- The foreground **Export** action registers and submits every
  background-eligible per-video continued-processing request before starting
  app-owned work or presenting the sheet. Work never waits for a background-task
  launch handler. An independent, picker-ordered app scheduler admits renders up
  to the resource-gate capacity.
- Starting export detaches the editor's player item and Optical Flow session so
  preview and export do not own two VideoToolbox pipelines simultaneously. The
  preview is rebuilt at the preserved playhead after the export sheet closes.
- Each active row can be cancelled independently. **Cancel All** sends
  cancellation to every pending or active attempt before waiting for in-flight
  readers and Optical Flow frames to drain. Rows remain visible as
  **Cancelling** until that drain completes and then become retryable.
- A render failure is recorded for that video without preventing later videos
  from being attempted. The same row then supports Retry; successful rows
  support Share and preserve their output while a failed or cancelled sibling
  is retried. Retry keeps the row identity but creates a new attempt identity.
- Failure to save a completed render to Photos is distinct from render failure;
  the shareable movie remains available and can be saved again.
- A movie is not eligible for Photos import until both the transferred video
  samples and the finalized output track reach the source video's intended end.
  An orderly early video EOF is treated as render failure instead of producing
  a movie that holds its final frame while audio continues.
- Every background-eligible video attempt receives a unique
  continued-processing task identifier under `app.muukii.farg.export.*`. The
  task owns that video's system runtime, progress, expiration, and completion,
  but it does not decide render concurrency. Its launch handler attaches to the
  already-running attempt and replays current progress; it never starts the
  render. Retrying a row creates a new attempt identifier, which is registered
  and submitted from the foreground Retry action before it enters the app
  scheduler.
- Attempts without Motion Blur are eligible for continued processing, including
  recipes with Tone Curve. On devices that advertise background GPU support,
  their requests ask for the GPU; otherwise they use default resources. The task
  reports truthful queue-admission progress from 0–5% based on all predecessor
  renders, its own render from 5–99%, and Photos import from 99–100%. Waiting
  subtitles identify the number of earlier videos rather than implying
  simultaneous encoding. App rows update at whole-percent resolution. Progress
  reporting does not prevent the system from expiring a task when conditions
  change.
- Motion Blur requires GPU-backed Optical Flow and is foreground-only. Färg does
  not submit a continued-processing request for an attempt whose recipe includes
  Motion Blur, even when the device advertises background GPU support. The export
  sheet shows a red **Keep Färg open** notice while any such attempt remains
  unsettled. Leaving Färg does not provide a supported pause, resume, or automatic
  cancellation boundary, so completion and output after leaving the foreground
  are not guaranteed.
- When one continued-processing request cannot be registered or submitted, only
  that video falls back to foreground execution. The header reports how many
  videos require Färg to remain open and includes the system scheduling error.
  This also provides a per-item fallback if a large selection exceeds the
  system's pending-request allowance; background continuation is not guaranteed
  for an unbounded number of videos.
- System expiration or system cancellation stops only the corresponding video.
  Explicit item or session cancellation remains authoritative while Photos is
  saving, so a cancelled attempt cannot later report successful completion.
- Completed exports are saved to the user's photo library when permission is
  granted and remain shareable from their stable list rows.

## Rendering dependency

The application owns the editor, LUT-library persistence, clip batches and
background export orchestration. The Farg project provides two frameworks for
both apps. `FargCamera` owns the full capture screen and coordinates saving
the original and the graded copy. `FargMedia` resolves LUTs from a read-only
catalog, renders live frames and thumbnails, and exports graded movies.
Camera saves and editor exports in the same process share one render gate.
LUT parsing, the ordered single-frame feature graph,
white-balance evaluation, and explicit presentation-time propagation are
provided by the `BrightroomParametric` product from the Brightroom git
submodule. Färg's sibling `FargMotionBlur` framework owns temporal-neighbor
composition and the VideoToolbox Optical Flow processor. The sibling
`FargStabilization` framework owns display-oriented source analysis, global-
camera-path planning, and the plan-to-frame geometry adapter. Neither sibling
imports the other. The `FargMedia` render pipeline supplies a generic pre-temporal
frame hook to combine both in one Preview/Export pass. Preview and Export
  evaluate Stabilization → Motion Blur → strategy-specific source handling →
  White Balance → Exposure → Tone Curve → Color Mixer → DaVinci Intermediate
  encoding or optional Base LUT → optional Look LUT → Grain → Rec.709
  Delivery. Tone Curve and Color Mixer use Brightroom's public `ToneCurveFeature`
  and `ColorMixerFeature`; their values, render identities, evaluation, and Metal
  kernels belong to the Brightroom package. Färg retains both editors and places
  both features as named members of its frame feature. Brightroom loads
  these kernels from its own resource bundle and uses `OSAllocatedUnfairLock`
  for the curve caches without raising its minimum supported OS. The build
  system compiles the `.metal` sources in `BrightroomColorAdjustmentKernels`;
  Tuist supplies that target's Core Image compiler/linker settings. No compiled
  color-adjustment libraries are committed or compiled at runtime. Film Grain
  and the input color transforms load their kernels from the `FargMedia`
  framework's `default.metallib`. Tone Curve and Color Mixer form the pre-grade adjustment
  stage, and Film Grain evaluates last.
