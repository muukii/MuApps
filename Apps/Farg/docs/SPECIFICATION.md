# Färg Specification

## Overview

Färg is an iPhone video editor for applying one color lookup table (LUT) recipe
to one or more videos. Preview and export evaluate the same shared adjustments
and temporal recipe, combined with each clip's LUT Input interpretation.
Preview evaluates that complete recipe at a fixed orientation-aware 1080p
target, while export preserves each source's display resolution. The app uses
its dedicated Färg icon and supports portrait orientation only.
The visible app name remains **Färg**, while Spotlight can also find the app
when a person searches for **Farg** without the diacritic.

## Privacy

- Färg does not collect or transmit personal data. It has no account system,
  developer-operated server, analytics, advertising, or tracking.
- Videos and LUTs explicitly selected through Photos, Files, or Shortcuts are
  processed on device. Photos and Files source movies are not copied into
  Färg's container; app-owned Shortcut inputs and rendered outputs remain
  inside the local app container or cache.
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
  action that applies a selected LUT and passes its rendered movie to the next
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
  presentation. Its trailing navigation-bar action opens the system Files picker
  for one or more movies, including movies stored on a connected external
  volume. The home navigation bar has no title; Settings remains available from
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
- The selected video plays in the editor preview. White Balance, Exposure, LUT,
  motion-blur, and grain settings remain shared across the collection. LUT Input
  is source interpretation and remains specific to each clip, so a batch may
  correctly mix cameras and Log encodings.
- The preview uses Färg-owned playback controls instead of the system video
  player interface. Preview audio starts muted. The controls provide play/pause,
  mute/unmute, current time, duration, and a timeline for seeking while keeping
  the video surface available for future editor-specific controls.
- The video surface is centered and fitted to the selected movie's presentation
  aspect ratio. Any remaining letterbox area belongs to the neutral editor
  stage instead of enlarging the player layer beyond the movie.
- Live Preview uses a fixed orientation-aware 1080p processing ceiling:
  1920×1080 for a landscape source, 1080×1920 for a portrait source, and
  1080×1080 for a square source. The display-oriented source is uniformly fitted
  inside that ceiling, never upscaled, and rounded down to hardware-compatible
  even dimensions.
- Preview resolution is independent of Editor bounds, display scale, effect-tab
  layout, and presentation transitions. Changing the visible player size cannot
  change the fixed Preview processing target.
- On physical devices, Preview prepares one temporal source topology per selected
  movie. LUT and Motion Blur enablement changes replace only the video
  composition on the existing player item. Strength updates its live temporal
  parameter, while White Balance, Exposure, and Grain changes update the live
  parametric document. These edits do not seek or reset the current playback
  position.
- Simulator Live Preview keeps `AVPlayerItem.videoComposition` unset and pulls
  decoded current frames through `AVPlayerItemVideoOutput` into a Färg-owned
  Core Image / Metal surface. This compatibility path preserves orientation,
  the fixed 1080p feature extent, LUT Input, LUT, adjustments, Grain, audio, and
  transport without relying on the iOS 27 Simulator's failing video-composition
  playback graph. Physical-device Preview and Export retain the custom
  compositor; Simulator does not synthesize unavailable Optical Flow.
- Preview audio mixes with music, podcasts, or other audio already playing
  outside Färg instead of interrupting it.
- The editor navigation bar places its close menu and **Settings** at the
  leading edge as separate Liquid Glass groups. The selected video's
  **Information** action and **Export** sit at the trailing edge as separate
  groups. Export remains disabled while an additional video selection is loading.
- **Information** presents the selected video's name and source category, then
  lazily reads duration, display-oriented resolution, nominal frame rate, codec,
  estimated video bitrate, dynamic range, color primaries, transfer function,
  and YCbCr matrix. It does not expose a Files path or Photos identifier.
- A collection containing one video uses the same editing model and layout as
  a larger batch.
- The editing surface follows the system Light or Dark appearance and uses
  semantic background, primary, and secondary styles to express hierarchy.
  The video stage remains neutral black around the fitted movie.
- In compact layouts, editing controls sit below the video. On wider portrait
  layouts, the controls move to a trailing inspector beside the video.
- The editor orders its regions as video player, **Videos** filmstrip, then
  editing controls. **Videos** stays outside the editing controls' vertical
  scroll view while its own filmstrip remains horizontally scrollable.
- Below **Videos**, a fixed bottom tab bar switches the editing controls among
  **Input**, **Look**, **Adjust**, **Motion**, and **Grain**. **Input** authors
  LUT Input for the selected video only. **Adjust** opens a nested toolbar
  containing **White Balance** and **Exposure** while preserving the active
  adjustment selection. Switching controls does not change the current video.
  The editor reserves the bar's measured height as a bottom inset, and the
  complete inset footprint prevents touches from reaching the scrolling
  controls underneath it.

## Shortcuts

- The **Open Video with LUT** action accepts a movie from a previous Shortcuts
  action and a LUT from the current Färg library.
- Running the action opens Färg and displays the movie in the
  editor with the selected LUT at 100% intensity.
- The action copies the supplied movie into app-owned cache storage before the
  temporary Shortcuts representation expires.
- A shortcut configured to receive movies in the share sheet can provide a
  Photos-to-Färg entry point.
- The **Apply LUT to Video** action runs without presenting the app UI, renders
  the supplied movie with the selected LUT at 100% intensity, and returns a
  QuickTime movie to the next Shortcuts action.
- Both Shortcuts actions remain LUT-specific and explicitly start with neutral
  White Balance and Exposure plus disabled motion blur and grain. An earlier
  interactive edit cannot leak its authored settings into a Shortcut request.
- On iOS 26, background App Intent runtime is system-bounded, so sufficiently
  long renders may be cancelled. The action's rendering boundary is prepared
  to adopt iOS 27 long-running intent execution when that SDK is used.

## LUT Input color

- Every clip starts with **As Recorded**, subtitled **No input color transform**.
  This preserves the existing Core Image source-metadata path and exact legacy
  feature order.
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
- An analytic profile is active only while a LUT is selected. Färg converts
  camera Log code values to scene-linear source RGB, converts source primaries
  to the linear Display-P3 working space, evaluates White Balance and Exposure,
  then converts to **DaVinci Wide Gamut / Intermediate** before the LUT. Film
  Grain follows the LUT.
- The input conversion is scene-referred and includes no OOTF, tone mapping, or
  default display rendering. An OOTF is not required for a camera-Log-to-linear
  source interpretation; it would introduce a display/system rendering intent
  that belongs to the selected LUT's output contract. **No LUT** therefore
  keeps the profile inert; emitting unrendered DWG/Intermediate would have
  neither a supported display transform nor a truthful delivery tag in the
  current product.
- The profile's published code-value normalization and the media file's actual
  **Video/Full Data Levels metadata** are separate contracts. AVFoundation must
  first expand the stored nominal range correctly; the analytic profile then
  evaluates normalized RGB code values. LUT Input does not override, infer, or
  repair incorrect or missing range metadata. A range mismatch can therefore
  change black level and contrast even when the transfer/gamut profile is
  correct.
- All bundled, individually imported, and linked LUTs remain visible and
  selectable with **As Recorded** and every analytic profile, including in a
  mixed-camera batch. Changing LUT Input does not clear the selected LUT.
- For an intended color-managed result, a LUT paired with an analytic profile
  should be authored for DaVinci Wide Gamut / Intermediate input and
  display-referred SDR Rec.709 output. `.cube` and image LUT files do not carry a
  standardized input-color-space declaration, so Färg neither infers
  compatibility nor filters or rejects a LUT selection.
- Core Image source color management is disabled only for active analytic input
  recipes, allowing the inverse-Log kernel to receive the recorded RGB code
  values. **As Recorded** retains automatic source color management.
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
  DWG/Intermediate LUT. It nevertheless remains available with every LUT Input
  and is evaluated like any other LUT. Selecting it with an analytic profile
  feeds DWG/Intermediate values into a LUT authored for Apple Log, so the result
  may differ from that starter's intended look; Färg does not block the pairing.
- Live Preview, LUT stills, and Export share the same analytic feature order.
  LUT still capture requests source-matched dynamic range and includes the
  clip's LUT Input in its cache identity. Exact code-value preservation by
  `AVAssetImageGenerator` remains an Apple Log / Apple Log 2 real-file device
  verification gate because a `CGImage` cannot retain Log-transfer metadata.
  Leica's internal ProRes video-level mapping likewise remains a real-file
  integration gate; scalar and Metal tests begin from normalized RGB values
  after AVFoundation's nominal-range expansion.

## LUT editing

- **No LUT** disables LUT processing.
- Färg currently supports LUTs whose final output is display-referred SDR
  Rec.709. Because supported LUT file formats do not provide a reliable
  standardized output-color-space declaration, every imported and bundled LUT
  is interpreted under that contract; LUTs authored for another output color
  space are not supported.
- Färg treats the authored Rec.709 result as a Gamma 2.4 mastering intent, then
  materializes Preview, LUT thumbnails, and Export through Core Media's Rec.709
  delivery color space. This compensates the final pixel values for standard
  Apple 1-1-1 playback without adding an Apple Log-specific processing branch
  or changing the LUT's source-input contract.
- Settings exposes **Help > LUT Color Management**. The page explains the fixed
  display-referred SDR Rec.709 LUT-output contract and its NCLC 1-1-1 export
  metadata. Its Resolve comparison checklist requires a matching final Rec.709
  output transform plus Rec.709 Color Space and Gamma tags, and identifies
  1-2-1 unspecified-transfer output as a different delivery contract. The page
  also separates metadata from pixel transforms and directs comparison toward
  video playback because Photos thumbnails can differ from playback.
- Färg installs **AppleLog1 Example** from its app bundle into the private LUT
  library on launch when that initial LUT record or stored copy is absent.
  The starter LUT uses the same validation and Application Support storage as
  Files-imported LUTs, so preview and export never render directly from the
  app bundle.
- Users can add further LUTs by importing individual files or linking a folder
  from Files.
- The LUT library imports `.cube`, `.png`, `.jpg`, and `.jpeg` LUT files from
  Files and stores private copies in Application Support.
- LUT display names use the source file name without its extension. Embedded
  `.cube` `TITLE` metadata is not used because authoring tools commonly write
  the same generic title into multiple LUT files.
- The LUT library can link a Files folder selected by the user. Färg remembers
  the authorized folder, scans it recursively while the app is
  active, and detects supported LUTs added, updated, or removed below it.
- Linked-folder changes are synchronized automatically. Added and updated LUTs
  are validated before Färg replaces the app-owned copies used for
  preview and export; removing a source LUT removes only its synchronized copy.
- While a large folder is synchronizing, its row reports the active phase and
  completed file count instead of remaining at an indeterminate waiting state.
- Linked LUTs preserve their Files directory hierarchy in the LUT library and
  identify their linked folder path in the editor's preview-backed selector.
  Directories without supported LUTs are not shown in Settings.
- In the editor's LUT selector, linked folders appear as navigable folder items
  alongside **No LUT** and individually imported LUTs. Opening a folder shows
  its direct LUTs and child folders, rebuilding the open level from the latest
  synchronized hierarchy when its contents change. The selector's Back control
  returns to the parent directory without flattening the Files hierarchy.
- The editor keeps the currently selected LUT visible when the selection
  changes, including selections supplied by Shortcuts or linked folders.
- Unlinking a folder stops future synchronization but preserves its current LUT
  copies as regular imported LUTs.
- LUTs imported individually from Files can be deleted from the LUT library.
  Linked LUTs are managed by changing their source folder.
- The editor applies the selected LUT at full intensity. It does not currently
  expose an intensity control.
- The **Look** control contains the **No LUT** choice and the preview-backed LUT
  selector.
- Every LUT choice in the editor includes a still preview. Färg captures the
  source video's first frame on load and refreshes that still when playback
  stops or a paused scrub settles. It does not evaluate every LUT continuously
  while the video is playing. Editor stills evaluate the current White Balance
  and Exposure before the LUT so each choice matches the live recipe.
- Settings includes a built-in color test and lets the user add multiple sample
  images from Photos. Each custom sample is copied into Application Support,
  normalized to a bounded JPEG, and given a required user-authored label such
  as a camera or Log profile.
- Settings presents preview samples in a horizontally scrolling strip. Scrolling
  only browses the strip; tapping a sample selects it as the common input for
  the LUT previews below. An Add Sample tile stays at the trailing end, while
  each custom sample exposes Rename and Delete through its context menu.
- The active Settings sample is applied to every LUT under identical input
  conditions. Each LUT row shows only the rendered result at the same aspect
  ratio as the source preview. Custom sample labels can be renamed and their
  app-owned copies can be deleted without changing the LUT library.

## White Balance

- White Balance is a shared part of the current video collection's recipe. Its
  **Temperature** and **Tint** controls appear together under **Adjust > White
  Balance** and represent relative creative corrections rather than absolute
  capture metadata.
- Temperature covers -3000 through +3000 K in 50 K increments. Negative values
  are cooler and positive values are warmer. Tint covers -100 through +100 in
  increments of 1; negative values move toward green and positive values move
  toward magenta.
- New sessions start with both axes at zero. The White Balance **Reset** returns
  Temperature and Tint to zero without changing Exposure.
- Brightroom evaluates both axes as one `CITemperatureAndTint` white-point
  transformation. White Balance is applied after optional Optical Flow motion
  blur and before Exposure and the selected LUT.
- White Balance changes update the live Brightroom parametric document without
  replacing the Preview composition, player item, or playhead.
- Editor LUT stills include both White Balance axes in their request identity
  and cache key. The **No LUT** still applies White Balance and Exposure without
  adding a LUT; obsolete results are discarded after either adjustment changes.
- Preview and export evaluate the same White Balance node in the same feature
  order. Existing Brightroom Temperature documents decode with neutral Tint.

## Exposure

- Exposure is a shared part of the current video collection's recipe. Its
  control appears under **Adjust > Exposure** and is authored in EV.
- The slider covers -2.0 through +2.0 EV in 0.1 EV increments. New sessions
  start at 0.0 EV, and **Reset** returns the adjustment to 0.0 EV.
- Exposure is applied after optional Optical Flow motion blur and White Balance,
  and before the selected LUT. It therefore changes the LUT's input and color
  response rather than only brightening the final display-referred result.
- Exposure changes update the live Brightroom parametric document without
  replacing the Preview composition, player item, or playhead.
- Editor LUT stills apply the current Exposure before every LUT. The **No LUT**
  still applies Exposure without adding a LUT, so every visible choice matches
  the same authored input conditions. Obsolete still results are discarded,
  and a short debounce prevents slider ticks from starting redundant work.
- Preview and export evaluate the same Exposure node in the same feature order.

## Optical Flow motion blur

- Motion blur is an optional shared part of the current video collection's
  recipe. Its enable switch and Strength control appear under **Motion**.
- Färg prepares previous, current, and next source frames and sends them to the
  iOS 26 VideoToolbox motion-blur processor with internal Optical Flow
  calculation enabled. It does not substitute a simple frame blend.
- Motion-blur rendering samples those frames at equal temporal offsets and
  normalizes variable-frame-rate input to its nominal fixed cadence. This keeps
  the timestamps supplied to Optical Flow truthful; the movie duration and
  copied audio timing do not change.
- Motion blur is applied before Brightroom's White Balance, Exposure, and LUT
  nodes, matching a temporal capture stage followed by color processing.
- Decoded source color is preserved through the temporal stage. When a LUT is
  selected, only the post-LUT image is rendered and tagged as Rec.709; the
  composition must not convert an Apple Log or wide-gamut source to Rec.709
  before the LUT evaluates it.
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
  Its enable switch and the **Intensity** and **Size** controls appear in the
  dedicated **Grain** tab.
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
- Grain is applied after the Brightroom parametric LUT, modeling a post-grade
  film-emulation stage; Optical Flow motion blur, when enabled, runs before
  both.
- Grain is a Färg-owned Brightroom parametric feature. Its authored parameters
  live in the same ordered editing document as the LUT, while the current
  frame's presentation time arrives separately as a render-time input.
- **Intensity** (1–100) controls the grain contrast. **Size** (1–100) controls
  the grain pitch relative to the output height, so the fixed-1080p preview and
  the source-resolution export show the same texture scale.
- Grain has no device-support requirement and remains available in Simulator.
  It does not change export background eligibility; only Motion Blur restricts
  an export to the foreground.
- LUT still thumbnails remain single-frame previews and do not attempt to
  display grain.

## Export

- The top-right **Export** action snapshots the shared parametric and
  motion-blur recipe and renders every video in picker order. Each input becomes
  a separate HEVC QuickTime movie; batch export never joins videos together.
- Every output uses its own source video's render resolution and average video
  bitrate as the encoder target. Audio tracks are preserved. LUT-only exports
  preserve source frame timing; motion-blur exports use the nominal fixed
  cadence described above. Because HEVC bitrate is an average target, a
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
- An export with a selected LUT carries Rec.709 primaries, transfer, and matrix
  metadata from the video-composition output through the asset reader and HEVC
  writer as NCLC 1-1-1. The output contract is determined by the LUT rather than
  copied from the source movie; the Core Media delivery transform changes the
  materialized pixel values, not these tags.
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
- LUT-only attempts are eligible for continued processing. On devices that
  advertise background GPU support, their requests ask for the GPU; otherwise
  they use default resources. The task reports truthful queue-admission progress
  from 0–5% based on all predecessor renders, its own render from 5–99%, and
  Photos import from 99–100%. Waiting subtitles identify the number of earlier
  videos rather than implying simultaneous encoding. App rows update at
  whole-percent resolution. Progress reporting does not prevent the system from
  expiring a task when conditions change.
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

The application owns product UI, LUT-library persistence, Photos integration,
and export orchestration. LUT parsing, the ordered single-frame feature graph,
white-balance evaluation, and explicit presentation-time propagation are
provided by the `BrightroomParametric` product from the Brightroom git
submodule. Färg's sibling `FargMotionBlur` framework owns temporal-neighbor
composition and the
VideoToolbox Optical Flow processor; the app-level render pipeline combines
both modules in one preview/export pass. Preview and Export evaluate Motion
Blur → White Balance → Exposure → LUT → Grain → Delivery. Film grain is a
Färg-owned host-defined parametric feature evaluated after the LUT; its
stitchable Metal Core Image kernel is compiled into the app's ordinary
`default.metallib`.
