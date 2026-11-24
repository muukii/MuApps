# Brightroom Specification

## Overview

Brightroom is a native macOS photo editor built on the open-source Brightroom
engine, which MuApps consumes through `submodules/Brightroom`. The editor is
product code of this app: the `PhotoEditor` module (`Sources/PhotoEditor`),
which the `BrightroomApp` target hosts. Components general enough for other
apps stay in the Brightroom library.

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
  adjustments in an inspector at the trailing edge.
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
    "Show Original, Revert and Reset".
  - **Revert to Original**.
  - Zoom: **Zoom Out**, a slider from the fit to the largest zoom, and
    **Zoom In**. The buttons zoom by a factor of two about the centre, as ⌘−
    and ⌘+ do, and the slider zooms at once. Zoom Out is disabled at the fit
    and Zoom In at the largest zoom; all three wait until the photo shows.
- Trailing:
  - **Adjust**, a toggle that shows and hides the inspector (⌃⌘I). Hiding
    the inspector by dragging its edge deselects Adjust too.
  - **More**: **Hide Histogram** and **Hide Filters**, which read **Show
    Histogram** and **Show Filters** while the histogram or the strip is
    hidden, then **Remove Filter** while a filter is applied.

## Photo

- The photo is fitted to its column inside a 12-point margin.
- A pinch, a Command-scroll and a smart-magnify double tap on the trackpad
  zoom it. Zoomed in, scrolling and dragging with the mouse pan it; at the
  fit, scrolling is left to the window.
- Zoomed in, a click (or Tab, with Full Keyboard Access) gives the photo the
  keyboard, and the arrow keys pan it by a tenth of the view, or nine tenths
  with Option. With Full Keyboard Access on, a focus ring shows inside the
  photo's edges while it has the keyboard.
- VoiceOver names the photo "Photo" and reads its zoom, such as "36%", as
  its value.

## Adjustments

The inspector shows a card for each section, in this order:

| Section | Controls |
| --- | --- |
| White Balance | Gray Point, Temperature, Tint |
| Basic | Exposure, Highlights, Shadows, Brightness, Contrast, Black Point, Texture, Clarity |
| Color | Saturation |
| Color Grading | 3-Way or Global wheels with their luminance; Blending and Balance (3-Way) |
| Blur | Radius |
| Vignette | Amount |
| Grain | Amount, Size, Roughness |

- **Cards.** White Balance and Basic start expanded, the others collapsed.
  Clicking a card's header expands or collapses it; its chevron shows while
  the pointer is over the header or the keyboard is on it. A card's context
  menu has **Reset**, which resets that section.
- **Section switches.** A card shows a switch while its section has values,
  or values it keeps. Switching it off removes the section's values from the
  photo, and switching it on puts them back and expands the card: one write
  each. The editor keeps a switched-off section's values only while the
  photo is open, and until the photo shows them again (an undo, for
  example). A switched-off card shows its kept values dimmed, and editing one
  switches the section back on.
- **Reset.** The footer's **Reset** returns every section to neutral in one
  write, and its **Reset Section** menu, like Image > Reset Section, resets
  one section. Reset keeps the filter and the crop.
- **Sliders.** Values read in whole numbers, as a percentage or a number
  ("12%", "12"). Most run from −100 to 100 with neutral at 0; Highlights,
  Blur's Radius, Vignette's Amount and Grain's three sliders run from 0 to
  100, Blending from 0 to 100 and Balance from −100 to 100. Temperature draws
  a blue-to-yellow track and Tint a green-to-pink one. Grain's Size and
  Roughness are disabled until its Amount is above 0.
- **Color Grading.** A picker chooses 3-Way (a wheel and a luminance slider
  for each of shadows, midtones and highlights, then Blending and Balance) or
  Global (one wheel for the whole image and its luminance); both edit the
  same grading, and the card opens in Global when only the global wheel is
  set. A wheel takes the pointer and, with Full Keyboard Access, the arrow
  keys; a double-click on it, or its context menu, resets its range. The
  card has a **Reset** button for the section.
- **Gray Point.** White Balance's eyedropper (tooltip "Click a neutral gray
  area in the photo"), which Image > Gray Point also turns on and off. While
  it is on, the badge over the photo says the same, and a click on the
  photo, under a crosshair, sets the white balance that makes that area
  neutral, in one write, and turns the gray point off. A click on an area too
  dark or too bright, or off the photo, shows "Choose a gray area that is
  neither black nor white" for two seconds and waits for another click.
  Escape, the eyedropper, Image > Gray Point and Revert to Original turn the
  gray point off.
- **What a write is.** Each completed operation is written once and is one
  undo action: a drag or a click on a slider or a wheel (at the mouse-up), a
  key press or a held key on a focused slider or wheel (at the key-up), a
  double-click that resets a slider or a wheel (clicked on a slider's track,
  the click is written first), each VoiceOver step, a section switched off
  or on, a reset, a filter choice and Revert to Original. A value in
  progress shows on the photo and in the inspector but is not written.

## Filters

- The strip under the photo starts with an **Original** tile, which removes
  the filter, then each group's tile, in its color, and the group's
  presets:
  - **C** (gray; "Color"): Vivid, Dramatic, Warm, Cool and Fade;
  - **BW** (white; "Black & White"): Mono and Noir.
- The presets are defined in the app's code, with ids in the app's namespace
  (`app.muukii.brightroom.preset.<name>`). No lookup tables (LUTs) ship yet.
- A thumbnail shows its preset over the centre square of the unedited photo
  and renders once, so edits never render it again. A tile's tooltip, and
  what VoiceOver reads for it, is its preset's name.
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
  shows, and gives the gray point's messages. VoiceOver announces each
  message. The badge takes no clicks.

## Show Original, Revert and Reset

- **Show Original** shows what Revert to Original would give, in the current
  crop, and writes nothing; an edit ends it. Holding M does the same while it
  is held, unless text is being edited: once the photo has loaded, the editor
  takes plain M while its window is key. The toggle shows on whenever the
  original shows, a held M included.
- **Revert to Original** writes, in one step, the photo without any
  adjustment or filter, with its crop returned to the whole image, level and
  unturned. It is enabled once the photo has loaded while an effect shows or
  the crop differs from the whole image (a crop that covers the same pixels
  as the whole image counts as unchanged). It also turns the gray point off.
- **Reset** and Image > Reset Adjustments return every section to neutral
  (see "Adjustments").

## Undo

- Edit > Undo (⌘Z) and Redo (⇧⌘Z) walk the window's edits: each write is one
  undo action, and an undo records its redo.
- Writes made in one event undo together, because AppKit groups the undo
  actions of each event. When an action first writes a value still in
  progress, such as a slider key held while Revert to Original is clicked,
  one Undo reverts both.
- An undo while a value is in progress drops that value: the photo shows the
  undone state.
- Each window has its own undo history. Opening another image in the window,
  or closing it, clears it.

## Menu bar

- **File:** New Window (⌘N), Open Image… (⌘O), Close (⌘W).
- **Edit:** Undo and Redo.
- **View:** Zoom In (⌘+; the editor's window also takes ⌘=), Zoom Out (⌘−),
  Zoom to Fit (⌘0), Show Original (with a checkmark while on), Hide
  Histogram, Hide Filters, and Hide Inspector (⌃⌘I), which hides the
  adjustments. Each show and hide item's title says what it does now: while
  the histogram, the strip or the inspector is hidden, its item reads Show
  Histogram, Show Filters or Show Inspector.
- **Image:** Revert to Original, Reset Adjustments, Reset Section (a submenu
  of the sections), Remove Filter, and Gray Point (with a checkmark while
  on).
- The View and Image items act on the editor in the key window, wherever
  focus is in it, through the actions of the editor's own controls, so the
  keyboard reaches each of them. Each is enabled when its control is: Zoom to
  Fit when Zoom Out is, Reset Section and its items as the inspector footer's
  menu and its items are, and Gray Point once the photo has loaded, whether
  or not the inspector shows. In a window without an image they are
  disabled.
- The editor's keys work without the menu bar. While its window is key, the
  window takes each key before the menu bar does, so a key runs once.

## Keyboard

| Key | Action |
| --- | --- |
| ⌘O | Open Image… |
| ⌘+ or ⌘= | Zoom In |
| ⌘− | Zoom Out |
| ⌘0 | Zoom to Fit |
| ⌃⌘I | Show or hide the adjustments, also after the inspector was collapsed by dragging |
| M, held | Show Original while held, unless text is being edited |
| Escape | Turn the gray point off while it is on; otherwise it reaches the window |
| Arrows, ⌥-arrows | Pan the zoomed-in photo while it has the keyboard |
| Left, Right | Select the previous or next preset while the filter strip has focus |
| Arrows, ⇧-arrows | Step a focused slider by 1, or by 10 with Shift: Up and Right raise it (Right lowers it in a right-to-left layout). On a focused color grading wheel, Left and Right turn the hue by 1° and Up and Down move the saturation by 1, ten times as far with Shift |
| Page Up, Page Down | Move a focused slider to its maximum or its minimum |

## Not yet

- Crop, straighten and rotate; the painted blur brush; export and saving;
  Open Recent and drag and drop; languages other than English.

## Debug launch arguments

- In Debug builds only, `-openSampleImage YES` opens a generated photo, a
  2400 × 1600 landscape with a date taken, in each new window that shows no
  image. It needs no file, so visual checks need no file access.
