# Brightroom Specification

## Overview

Brightroom is a native macOS photo editor built on the open-source Brightroom
engine, which MuApps consumes through `submodules/Brightroom`. The editor is
product code of this app: the `PhotoEditor` module (`Sources/PhotoEditor`),
which the `BrightroomApp` target hosts. Components general enough for other
apps stay in the Brightroom library. The photo's adjustments render with
GradingKit's calibrated calculations (FluidGroup/BrightroomGradingKit,
through `submodules/BrightroomGradingKit`); see "Rendering". A RAW photo's
Exposure changes its RAW development (see "RAW photos"), which needs
Brightroom's non-destructive RAW development (FluidGroup/Brightroom#365):
until that is merged, the development checkout of `submodules/Brightroom`
carries it (`AGENTS.md`, "Module rules").

- Platform: macOS 26.0 or later, as a native SwiftUI app (not Mac Catalyst).
- Bundle identifier `app.muukii.brightroom`; the visible app name is
  **Brightroom**.
- The app is not part of App Store distribution
  (`.mise/appstore-apps.json`).
- Edits are not saved or exported yet: closing a window discards its edit.

## Windows

- Each window edits one image. The app opens a window at launch, 1200 × 800
  points by default; File > New Window (⌘N) opens more. Windows resize, tab
  and go full screen as Mac windows do.
- Every window is dark, whatever the system appearance.
- A window without an image shows **No Image**, "Open an image to edit it.",
  and an **Open Image…** button.
- **Open Image…**, the button and File > Open Image… (⌘O, after New
  Window), opens the system file picker for image files. The app reads only
  the files the user chooses. The menu item acts on the key window and is
  disabled while no window is open; ⌘N, then ⌘O, opens an image then.
- The chosen image replaces the window's image. The editor starts afresh for
  it (its zoom, section switches and tool), the previous edit is discarded,
  and the window's undo history is cleared.
- If the chosen file cannot be opened, an alert titled "The image could not
  be opened" gives the reason: the system's (for example, for a file the app
  may not read), or "The file may be damaged or use a format Brightroom
  doesn’t recognize." for a file that is not an image the app can read. The
  window keeps the image it had.
- **Title:** the file name without its extension.
- **Subtitle:** when the photo was taken and its pixel size, as in "Nov 2,
  2020 at 1:35 PM · 4032 × 3024".
  - The date is the file's EXIF DateTimeOriginal, otherwise its TIFF
    DateTime, in the user's locale and date format.
  - It reads as the camera recorded it, with no time-zone conversion: a photo
    taken at 1:35 PM shows 1:35 PM wherever the window is.
  - Without a date the subtitle is the pixel size alone ("4032 × 3024").
- ⌘W closes the window. There is no Done or Cancel: nothing presents the
  editor modally, and Revert to Original returns the photo to how it opened.

## Editor layout

- The editor fills the window: the photo on a dark column, a histogram over
  the photo's top leading corner, the filter strip under the photo, and the
  adjustments in an inspector at the trailing edge. In crop mode the
  inspector shows the crop panel instead, and the histogram and the filter
  strip are hidden (see "Crop").
- The inspector is full height, with its own part of the toolbar, and 280 to
  420 points wide (330 by default). The photo's column is at least 480 × 360
  points.
- The editor's toolbar items sit around the window's title and subtitle.
- While the image loads, a progress indicator shows where the photo will be;
  the toolbar and the inspector show meanwhile, with the controls that need
  the image disabled. If the image cannot be decoded, "The image could not be
  loaded" shows in place of the photo.

## Toolbar

- Leading:
  - **Show Original**, a toggle (tooltip "Show Original (hold M)"); see
    "Show Original, Revert and Reset". It is disabled in crop mode.
  - **Revert to Original**.
  - Zoom: **Zoom Out**, a slider from the fit to the largest zoom, and
    **Zoom In**. The buttons zoom by a factor of two about the centre, as ⌘−
    and ⌘+ do, and the slider zooms at once. Zoom Out is disabled at the fit
    and Zoom In at the largest zoom; all three wait until the photo shows,
    and are disabled in crop mode, where a pinch zooms the image under the
    crop guide instead.
- Trailing:
  - **Adjust**, a toggle that shows and hides the inspector with the
    adjustments, as ⌃⌘I does (tooltip "Adjust (⌃⌘I)"). In crop mode it
    shows the adjustments, which leaves crop mode, and its tooltip reads
    "Adjust": ⌃⌘I hides the inspector there. Hiding the inspector by
    dragging its edge deselects the tool too.
  - **Crop**, a toggle (tooltip "Crop (C)") that enters and leaves crop
    mode, enabled once the photo has loaded; see "Crop".
  - **More**: **Hide Histogram** and **Hide Filters**, which read **Show
    Histogram** and **Show Filters** while the histogram or the strip is
    hidden, then **Remove Filter** while a filter is applied. In crop mode
    the first two are disabled and read Show Histogram and Show Filters.

## Photo

Outside crop mode the photo shows the edited result; crop mode shows the
image uncropped under the crop guide instead (see "Crop").

- The photo is fitted to its column inside a 12-point margin.
- A pinch, a Command-scroll and a smart-magnify double tap on the trackpad
  zoom it. Zoomed in, scrolling and dragging with the mouse pan it; at the
  fit, scrolling is left to the window.
- Zoomed in, a click (or Tab, with Full Keyboard Access) gives the photo the
  keyboard, and the arrow keys pan it by a tenth of the view, or nine tenths
  with Option. With Full Keyboard Access on, a focus ring shows inside the
  photo's edges while it has the keyboard.
- VoiceOver names the photo "Photo" and reads its zoom, such as "36%", as
  its value; in crop mode it reads the crop's size and angle instead.

## Adjustments

The inspector shows a card for each section, in this order. The sections
are Lightroom's Light, Color and Effects panels (Lightroom, not Lightroom
Classic), with their controls' English names, in Lightroom's order:

| Section | Controls |
| --- | --- |
| Light | Exposure, Contrast, Highlights, Shadows, Whites, Blacks |
| Color | White Balance (the White Balance Selector), Temp, Tint, Vibrance, Saturation; Color Grading, a group within the card: 3-Way or Global wheels with their luminance, and Blending and Balance (3-Way) |
| Effects | Texture, Clarity, Dehaze, Vignette, Grain, Size, Roughness |

- **What Lightroom has and the editor has not.** Lightroom's Curve (in its
  Light panel), its white balance presets, its Color Mixer, the Shadows,
  Midtones and Highlights views of its Color Grading (beside 3-Way and
  Global), its Glow (in the Effects panel of its current versions), and its
  vignette's Midpoint, Roundness, Feather and Highlights have no counterpart
  here. The editor has no control for brightness or for a blur of the whole
  photo, which Lightroom has neither of; Reset removes them from a photo
  that has them.
- **Cards.** Light and Color start expanded, and Effects collapsed unless
  the photo opens with values in it. Clicking a card's header expands or
  collapses it; its chevron shows while the pointer is over the header or
  the keyboard is on it. A card's context menu has **Reset**, which resets
  that section.
- **Section switches.** A card shows a switch while its section has values,
  or values it keeps. Switching it off removes the section's values from the
  photo, and switching it on puts them back and expands the card: one write
  each. Color's switch covers its white balance, Vibrance, Saturation and
  Color Grading together. The editor keeps a switched-off section's values
  only while the photo is open, and until the photo shows them again (an
  undo, for example). A switched-off card shows its kept values dimmed, and
  editing one switches the section back on.
- **Reset.** The footer's **Reset** returns every section to neutral in one
  write, and also removes brightness and a blur of the whole photo, which no
  card shows, and returns a RAW photo's development to its shooting settings
  (see "RAW photos"); it is enabled while there is any of that to reset. Its
  **Reset Section** menu, like Image > Reset Section, resets one section:
  each item is enabled while its section has values or kept values, and the
  menu while one of its items is, so brightness or a blur alone enables
  Reset only. Reset keeps the filter and the crop.
- **Sliders.** Values read in whole numbers, as a percentage or a number
  ("12%", "12"), on the editor's own scales rather than Lightroom's. Most
  run from −100 to 100 with neutral at 0; Highlights, Vignette and the three
  grain sliders run from 0 to 100, Blending from 0 to 100 and Balance from
  −100 to 100. Whites, Blacks, Vibrance, Texture, Clarity and Dehaze read
  their amount as a percentage. Blacks above 0 lifts the darkest tones and
  below 0 deepens them, as Lightroom's Blacks does. Highlights and Vignette
  move the other way from Lightroom's sliders of the same names: moving
  right, Highlights recovers (darkens) the brightest tones and Vignette
  darkens the edges, where Lightroom recovers highlights to the left of 0
  and darkens the edges below 0. Neither brightens: the editor writes only
  highlight recovery, though GradingKit's Highlights calculation could also
  brighten (see "Rendering"), and Brightroom's vignette only darkens. Temp
  draws a blue-to-yellow track and Tint a green-to-pink one. Grain, Size and
  Roughness read as numbers, and Size and Roughness are disabled until
  Grain is above 0.
- **Color Grading.** A group at the end of the Color card, under a **Color
  Grading** header whose chevron turns as a click anywhere on it expands or
  collapses the group. It starts expanded when the photo opens with a
  grading, expands when switching Color on puts a grading back, keeps its
  state when the card is collapsed and expanded, and comes back as it was
  after crop mode. A picker chooses 3-Way (a wheel and
  a luminance slider for each of shadows, midtones and highlights, then
  Blending and Balance) or Global (one wheel for the whole image and its
  luminance); both edit the same grading. The group first opens in Global
  when only the global wheel is set, and afterwards keeps the layout it last
  showed, also when it or the card is collapsed and expanded or comes back
  after crop mode. A wheel takes the pointer and, with Full Keyboard Access,
  the arrow keys; a double-click on it, or its context menu, resets its
  range. The group's **Reset** button, and **Reset** in the group's context
  menu (elsewhere in the card the context menu resets the section), return
  the grading to neutral in one write. In a switched-off card they forget
  the kept grading instead and write nothing, as a section's Reset does with
  only kept values, so the card's other kept values stay off.
- **White Balance Selector.** The eyedropper in the Color card's White
  Balance row (tooltip "Click a neutral gray area in the photo"), which
  Image > White Balance Selector also turns on and off. While it is on, the
  badge over the photo says the same, and a click on the photo, under a
  crosshair, sets the white balance that makes that area neutral (the gray
  point), in one write, and turns the selector off. A click on an area too
  dark or too bright, or off the photo, shows "Choose a gray area that is
  neither black nor white" for two seconds and waits for another click.
  Escape, the eyedropper, Image > White Balance Selector and Revert to
  Original turn it off.
- **What a write is.** Each completed operation is written once and is one
  undo action: a drag or a click on a slider or a wheel (at the mouse-up), a
  key press or a held key on a focused slider or wheel (at the key-up), a
  double-click that resets a slider or a wheel (clicked on a slider's track,
  the click is written first), each VoiceOver step, a section switched off
  or on, a reset, a filter choice and Revert to Original, and in crop mode
  each crop operation (see "Crop writes"). A value in progress shows on the
  photo and in the inspector but is not written.

## Filters

- The strip under the photo starts with an **Original** tile, which removes
  the filter, then each group's tile, in its color, and the group's
  presets:
  - **C** (gray; "Color"): Vivid, Dramatic, Warm, Cool and Fade;
  - **BW** (white; "Black & White"): Mono and Noir.
- The presets are defined in the app's code, with ids in the app's namespace
  (`app.muukii.brightroom.preset.<name>`). No lookup tables (LUTs) ship yet.
- A thumbnail shows its preset over the centre square of the unedited photo
  and renders once, so edits never render it again. On a RAW photo the
  unedited photo is the photo as developed, so a new Exposure renders the
  thumbnails again once it is developed (see "RAW photos"). A tile's
  tooltip, and what VoiceOver reads for it, is its preset's name.
- A click selects a preset, and while the strip has focus the Left and Right
  arrows select the previous or next one, Original first: one write each.
  Selecting the selected preset writes nothing. Full Keyboard Access reaches
  the strip as it does any control; otherwise only a click focuses it, so no
  arrow key changes the filter before the strip is used.
- The strip shows the photo's filter, not a value in progress. A selection
  from the arrows or from outside the strip, such as Remove Filter or an
  undo, scrolls its tile to the centre. A click leaves the strip where it is,
  unless its tile is cut off at an end, which then scrolls only as far as
  shows it.
- View > Hide Filters, and the same item in More, hide the strip; while it
  is hidden the item reads Show Filters and shows it. The strip shows by
  default.

## Histogram

- The panel over the photo's top leading corner shows a histogram of what
  the photo shows (red, green and blue, added together where they overlap),
  over the 8-bit Display P3 values of the pixel under the pointer
  ("R: 128   G: 64   B: 32"), or dashes off the photo.
- It is measured on a copy whose long side is at most 1024 pixels, never
  finer than the preview the photo shows, and is measured again at most
  every 100 ms while the photo changes.
- VoiceOver reads it as "Histogram", with the share of the photo clipped to
  black and to white; the readout is left out.
- View > Hide Histogram, and the same item in More, hide it; while it is
  hidden the item reads Show Histogram and shows it. It shows by default.
- A badge at the top centre of the photo says "Original" while the original
  shows, and gives the White Balance Selector's messages. VoiceOver announces
  each message. The badge takes no clicks.

## Rendering

- The editor renders the photo's adjustments with GradingKit's calibrated
  calculations, installed into Brightroom's renderers. The photo, the filter
  thumbnails, the histogram and its readout, and the White Balance Selector
  all use the same calculations, so they agree with one another.
- GradingKit calculates Exposure, Highlights, Shadows, Whites, Blacks,
  Vibrance, Saturation, Color Grading, Texture, Clarity, Dehaze and Grain
  (with its Size and Roughness), also inside a filter preset: the
  saturation of Vivid, Mono and Noir, and the shadows and highlights of
  Dramatic. Contrast, Temp, Tint and the vignette, and the presets'
  contrast, white balance and fade, keep Brightroom's own calculations.
- A slider writes the same value as it would without GradingKit; what
  changes is how the value looks. For example, Dehaze keeps detail in the
  darkest tones, which Brightroom's calculation turns black; Blacks lifts
  the darkest tones without graying the rest of the photo; and a positive
  Exposure eases the brightest tones toward white, where Brightroom's
  multiplies every tone by the same factor.
- The White Balance Selector measures the clicked area as the preset and
  Exposure render it with GradingKit.
- On a RAW photo, Exposure is the RAW development's, calculated by Core
  Image's RAW decoder rather than GradingKit, and until the photo is
  developed, Core Image's linear exposure approximates it (see "RAW
  photos").

## RAW photos

- A camera RAW file, such as a DNG, opens as a RAW photo: Brightroom keeps
  its sensor data and develops it, first with the shooting settings (the
  white balance as shot and no exposure change).
- **Exposure** on a RAW photo changes the exposure of its development, which
  Brightroom applies to the sensor data before every adjustment, the filter
  and the crop. The slider reads and steps as on any photo: −100 to 100,
  where 100 is 1.8 EV, with neutral at 0, and each completed operation is
  one write and one undo action.
- **What stays after development.** Brightroom's RAW development has only a
  white balance and an exposure, and the editor changes only the exposure.
  Contrast, Highlights, Shadows, Whites and Blacks, the rest of the Light
  card, Temp and Tint (a white balance applied after development, not the
  RAW's own), the White Balance Selector, every Color and Effects control
  and the filters apply after development, as on any photo.
- **While Exposure changes.** The photo is developed again for each written
  exposure: about a fifth of a second for a 12-megapixel RAW (0.16 to 0.20
  seconds from the write to the developed photo, measured on an Apple
  silicon Mac). During a drag, and from the release until the photo is
  developed, the photo, the histogram and the White Balance Selector show
  the photo as developed with the exposure it lacks applied first, before
  the filter and every adjustment, where the development applies it, as
  Core Image's linear exposure; then the developed photo replaces it, at the
  same zoom. For a demosaiced RAW such as Apple ProRAW the two match: on a
  12-megapixel ProRAW, 99% of pixels within one 8-bit level from −1.8 to
  +1.8 EV, without a filter and with Dramatic, the highlights the
  development clips included. The development of a camera's sensor data exposes before its
  tone curve and can recover highlights, so its result can differ, by tens
  of levels on Brightroom's synthetic Bayer sample.
- **Show Original** shows the shooting settings the same way: the photo as
  developed, with its exposure taken back first.
- The histogram measures the developed photo, and the filter thumbnails show
  it (see "Filters").
- Light's switch, its kept values and Reset Section include the exposure of
  the development. **Reset** and **Revert to Original** return the
  development to the shooting settings, its white balance too, which no
  control shows.
- An exposure adjustment a RAW photo's edit already has, which the editor
  never writes on a RAW photo, stays an adjustment after development: the
  Exposure slider shows the development's exposure, and Light's switch,
  Reset Section, Reset and Revert remove the adjustment with the rest of the
  card.
- **Undo** takes back one Exposure change, development included, and the
  photo is developed again.

## Crop

- **Entering.** The toolbar's **Crop**, C and Image > Crop enter crop mode
  once the photo has loaded. Entering is an action: a value still in
  progress is written first, Show Original ends and the White Balance
  Selector turns off. The inspector shows the crop panel, and the photo
  shows the image uncropped, with its edits, straightened and turned as its
  crop is: the crop fills the crop guide, and the rest shows dimmed around
  it. The vignette follows the guide.
- **Leaving.** Return, Escape, C, Crop and Image > Crop leave crop mode for
  what the inspector showed before it: the adjustments, or nothing (the
  inspector hidden). Adjust leaves it for the adjustments, and hiding the
  inspector (⌃⌘I, View > Hide Inspector, or dragging its edge) leaves it
  with the inspector hidden. A crop operation still in progress is written
  as crop mode ends. The photo then shows the cropped result, fitted when
  the crop's size changed and otherwise at the zoom it had. The adjustments
  come back as they were: scrolled where they were, with the same cards
  expanded, and with the Color Grading group expanded or collapsed and in
  the layout it showed.
- **What crop mode turns off.** Show Original (the toggle, View > Show
  Original and holding M), the zoom controls (the toolbar's, ⌘+, ⌘=, ⌘−, ⌘0
  and the View menu's) and the White Balance Selector are disabled. The
  histogram and the filter strip are hidden, and their items in View and
  More are disabled and read Show Histogram and Show Filters; both come back
  as they were when crop mode ends. Revert to Original, Reset Adjustments,
  Reset Section and Remove Filter stay available.

### The crop guide

- The guide rests centred in the photo's column, 20 points inside its
  edges, as large as its aspect ratio allows: a 1-point frame with marks at
  its corners and at the middle of its sides. The image outside the guide is
  dimmed, less while the guide or the image moves, when a rule-of-thirds
  grid shows inside it.
- Dragging a corner or an edge resizes the guide over the still image; the
  pointer shows the frame-resize cursors over them. 0.8 seconds after the
  mouse-up, the guide eases back to the centre at its largest, taking the
  image with it, so it shows the same selection; a press on the image
  before then puts this off until 0.8 seconds after its mouse-up. The crop
  keeps at least 128 pixels on its shorter side.
- Dragging inside the guide, or on the image around it, moves the image
  under the guide; a click without a drag changes nothing. A trackpad scroll
  moves the image with momentum, and a mouse wheel moves it by steps. A
  pinch, a Command-scroll or a Command-wheel zooms the image about the
  pointer, which changes the crop. At rest the image covers the guide.
- A click gives the photo the keyboard (Tab does too with Full Keyboard
  Access, which also shows a focus ring inside its edges), and the arrow
  keys then move the crop a point on screen, or 10 points with Shift. Other
  keys, Return and Escape among them, reach the editor. Leaving crop mode
  gives the keyboard back to the window, unless the photo is zoomed in and
  its arrow keys pan it.
- Only the pointer and the trackpad change the crop's size. VoiceOver reads
  the crop's output size and straighten angle, such as "3,024 × 2,016,
  2.5°", as the photo's value.

### The crop panel

- **Aspect Ratio.** A menu of **Freeform**, the default, and **Original**,
  the photo's own proportions, then **Square**, **16:9**, **10:8**, **7:5**,
  **4:3**, **5:3** and **3:2**; at the row's end, a control with
  **Landscape** and **Portrait** segments. The ratios read in the chosen
  orientation, such as 9:16 in portrait. Freeform and Square disable the
  orientation control, which then shows the crop's own orientation, the one
  a ratio chosen next takes. Choosing a ratio or an orientation locks the
  guide to it: a crop that has the ratio keeps its place, and any other
  becomes the largest crop of the ratio centred in the photo.
- **Rotation.** **Straighten**, a slider from −45° to 45° that reads to a
  tenth of a degree, such as "2.5°", and treats anything within half a
  degree of 0 as level. While it moves, the image turns under the guide;
  when its operation ends, the selection is fitted inside the straightened
  image. With the keyboard it steps by 1°, or 10° with Shift, as the other
  sliders step, and a double-click levels it. **Rotate Left** and **Rotate
  Right** (tooltips "Rotate Left (⌘R)" and "Rotate Right (⌥⌘R)") turn the
  photo a quarter counterclockwise or clockwise, and a locked ratio turns
  with it: 16:9 becomes 9:16, and Original stays Original.
- **Reset Crop**, in the footer and in the Image menu: the whole photo,
  level and unturned, with the ratio unlocked (Freeform). It is enabled
  while the crop differs from that or a ratio is locked.
- The panel follows the photo: a turn turns the orientation, a reset shows
  Freeform, and Straighten shows the crop's angle, also after an undo.

### Crop writes

- Each completed crop operation is written once and is one undo action: a
  guide resize (at the mouse-up), an image move once the image rests (0.2
  seconds after its last input, momentum included), a run of arrow keys
  (once the keys are up), a Straighten operation (at its end), a turn,
  Reset Crop, and a ratio or an orientation that changes the crop. An
  operation that leaves the crop on the same pixels, such as a click on a
  corner, writes nothing. Loading the crop (entering crop mode, an undo),
  the guide's way back to the centre and choosing Freeform write nothing
  either.
- An action while a crop operation is still in progress, such as Revert to
  Original, a turn or Reset Crop while the image settles after a scroll,
  first writes that operation; the two writes undo together (see "Undo").
- ⌘Z and ⇧⌘Z in crop mode first write a crop operation still in progress,
  such as an image still settling after a scroll, and then undo or redo:
  Undo takes back that operation, not the step before it, and Redo then has
  nothing to redo, as after any new edit. Undo or Redo chosen from the Edit
  menu with the pointer does not write it first: an undo or a redo that
  changes the crop drops the operation, and one that keeps the crop lets it
  finish and write, which clears Redo.
- An undo or a redo in crop mode shows the restored crop. Under a locked
  ratio, a restored crop turned the other way turns the ratio with it, and
  one that lacks the ratio unlocks it (Freeform), so the guide shows the
  crop as it is.

### Rotating outside crop mode

- Image > Rotate Counterclockwise (⌘R) and Rotate Clockwise (⌥⌘R) also work
  outside crop mode, once the photo has loaded: each turns the photo a
  quarter in one write, keeping the selected area, after a value still in
  progress as a write of its own. A locked ratio turns with the photo, also
  when an undo or a redo turns it, so crop mode then shows the turned crop
  under the turned ratio.

## Show Original, Revert and Reset

- **Show Original** shows what Revert to Original would give, in the current
  crop, and writes nothing (on a RAW photo, the shooting settings as "RAW
  photos" says); an edit ends it, and so does entering crop mode, where it is
  disabled. Holding M does the same while it is held, unless text is being
  edited: once the photo has loaded, and outside crop mode, the editor takes
  plain M while its window is key. The toggle shows on whenever the original
  shows, a held M included.
- **Revert to Original** writes, in one step, the photo without any
  adjustment or filter, with its crop returned to the whole image, level and
  unturned, its aspect ratio unlocked (Freeform), and a RAW photo's
  development returned to its shooting settings. It is enabled once the
  photo has loaded while an effect shows, a RAW photo's development differs
  from its shooting settings, or the crop differs from the whole image (a
  crop that covers the same pixels as the whole image counts as unchanged).
  It also turns the White Balance Selector off. In crop mode it first writes
  a crop operation still in progress.
- **Reset** and Image > Reset Adjustments return every section to neutral
  (see "Adjustments").

## Undo

- Edit > Undo (⌘Z) and Redo (⇧⌘Z) walk the window's edits: each write is one
  undo action, and an undo records its redo.
- Writes made in one event undo together, because AppKit groups the undo
  actions of each event. When an action first writes a value still in
  progress, such as a slider key held while Revert to Original is clicked,
  or a crop operation in progress, such as an image still settling after a
  scroll when Revert to Original is clicked or ⌘R is pressed, one Undo
  reverts both.
- An undo while a value is in progress drops that value: the photo shows the
  undone state. In crop mode, ⌘Z and ⇧⌘Z instead write a crop operation in
  progress first (see "Crop writes").
- Each window has its own undo history. Opening another image in the window,
  or closing it, clears it.

## Menu bar

- **File:** New Window (⌘N), Open Image… (⌘O), Close (⌘W).
- **Edit:** Undo and Redo.
- **View:** Zoom In (⌘+; the editor's window also takes ⌘=), Zoom Out (⌘−),
  Zoom to Fit (⌘0), Show Original (with a checkmark while on), Hide
  Histogram, Hide Filters, and Hide Inspector (⌃⌘I), which hides the
  adjustments, or in crop mode the crop panel, leaving crop mode; the key
  does the same. Each show and hide item's title says what it does now:
  while the histogram, the strip or the inspector is hidden, its item reads
  Show Histogram, Show Filters or Show Inspector. In crop mode the zoom
  items, Show Original and the histogram's and the strip's items are
  disabled; the last two then read Show Histogram and Show Filters.
- **Image:** Crop (C; with a checkmark in crop mode), Rotate Counterclockwise
  (⌘R), Rotate Clockwise (⌥⌘R), Reset Crop, Revert to Original, Reset
  Adjustments, Reset Section (a submenu of the sections: Light, Color and
  Effects), Remove Filter, and White Balance Selector (with a checkmark
  while on).
- The View and Image items act on the editor in the key window, wherever
  focus is in it, through the actions of the editor's own controls, so the
  keyboard reaches each of them. Each is enabled when its control is: Zoom to
  Fit when Zoom Out is, Reset Section and its items as the inspector footer's
  menu and its items are, Crop and the rotations once the photo has loaded,
  Reset Crop as the crop panel's button is (so only in crop mode), and White
  Balance Selector once the photo has loaded and outside crop mode, whether
  or not the inspector shows. In a window without an image they are disabled.
- The editor's keys work without the menu bar. While its window is key, the
  window takes each key before the menu bar does, so a key runs once. C is
  the editor window's own key: while that window is key the editor takes
  it, unless text is being edited there, and the menu item only shows it.

## Keyboard

| Key | Action |
| --- | --- |
| ⌘O | Open Image… |
| ⌘Z, ⇧⌘Z | Undo, Redo; in crop mode a crop operation in progress is written first, so Undo takes it back |
| ⌘+ or ⌘= | Zoom In, outside crop mode |
| ⌘− | Zoom Out, outside crop mode |
| ⌘0 | Zoom to Fit, outside crop mode |
| ⌘R | Rotate Counterclockwise |
| ⌥⌘R | Rotate Clockwise |
| C | Enter or leave crop mode once the photo has loaded, unless text is being edited in the editor's window; a held C does it once |
| ⌃⌘I | Show or hide the inspector, as View > Show Inspector and Hide Inspector do, also after it was collapsed by dragging: it shows with the adjustments, and hiding it leaves crop mode |
| M, held | Show Original while held, unless text is being edited, outside crop mode |
| Return | Leave crop mode; outside it, Return reaches the window |
| Escape | Leave crop mode; outside it, turn the White Balance Selector off while it is on, and otherwise Escape reaches the window |
| Arrows, ⌥-arrows | Pan the zoomed-in photo while it has the keyboard |
| Arrows, ⇧-arrows, in crop mode | Move the crop a point on screen, or 10 points with Shift, while the photo has the keyboard |
| Left, Right | Select the previous or next preset while the filter strip has focus |
| Arrows, ⇧-arrows | Step a focused slider by 1, or by 10 with Shift: Up and Right raise it (Right lowers it in a right-to-left layout). On a focused color grading wheel, Left and Right turn the hue by 1° and Up and Down move the saturation by 1, ten times as far with Shift |
| Page Up, Page Down | Move a focused slider to its maximum or its minimum |

## Not yet

- The painted blur brush; flipping and perspective correction; resizing the
  crop from the keyboard or with VoiceOver, straightening with the
  trackpad's rotate gesture, and Shift or Option while resizing the crop
  guide; export and saving; Open Recent and drag and drop; languages other
  than English.

## Debug launch arguments

- In Debug builds only, `-openSampleImage YES` opens a generated photo, a
  2400 × 1600 landscape with a date taken, in each new window that shows no
  image. It needs no file, so visual checks need no file access.
- In Debug builds only, `-startTool crop` opens each editor in crop mode,
  which it leaves for the adjustments, so a visual check of crop mode needs
  no input.
