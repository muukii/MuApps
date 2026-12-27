# Fil Specification

## Overview

Fil is an iPhone camera app whose primary capture format is Apple ProRAW,
saved to the photo library as an A11 JPEG. It runs in portrait only and uses
the back camera. The swiftui-camera package drives the capture session,
live preview, lens selection, focus and shutter. Fil handles A11 development,
Photos access and the in-session gallery.

The current capture screen is an engineering surface that exercises the
capture engine. The production visual design will be chosen from Mobbin UI
reference research; until then, the layout below describes behavior rather
than final styling.

## Privacy

- Fil has no account, server, analytics, advertising, or tracking. Captures
  stay on the device and go only to the person's photo library.
- Fil requests camera access and **add-only** Photos access. It never reads
  the photo library.

## Launch and permissions

- On launch, Fil checks for a back camera. On a device without one, such as
  the Simulator, it shows **No camera available** instead of requesting any
  permission. Debug builds on Simulator can opt into swiftui-camera's test
  pattern with the `-FilSimulatedCamera` launch argument.
- Fil then requests camera access. If access is denied or restricted, it shows
  **Camera access is off** with an **Open Settings** button.
- With camera access granted, Fil starts the preview and requests add-only
  Photos access. The shutter stays disabled until access is granted.
- If Photos access is denied, the preview still runs, but the shutter is
  dimmed and disabled, a notice explains that Fil can't save captures, and an
  **Allow Photos Access** button opens Settings.
- Whenever the app becomes active again, Fil re-checks both permissions, so
  access granted in Settings takes effect without relaunching.

## Capture format

- On Apple ProRAW iPhones, Fil develops the temporary DNG at capture resolution
  and saves one Display P3 JPEG to Photos. The DNG is discarded even on failure.
  The thumbnail updates from the finished JPEG after a successful save.
- The fixed A11.xmp recipe uses Brightroom and BrightroomGradingKit for tone,
  RGB curves, eight-color mixing, texture, clarity, dehaze and grain. Apple RAW
  decoding replaces Adobe Color. Parametric darks, detail, noise reduction and
  vignetting approximate Lightroom.
- When Apple ProRAW is unavailable, Fil captures HEIF and shows a notice.
  If the output also lacks HEIF support, it saves the camera's JPEG.
  Both fallback formats are saved without A11 processing.
- The format badge at the top left shows **ProRAW → A11 JPG**, **HEIF** or **JPEG**.
- Captures use the highest quality prioritization. Responsive capture is
  enabled where supported, so a new capture can start while earlier ones are
  still processing.

## Resolution

- The top bar offers the sizes of the selected lens: the standard 12 MP size
  and, when that camera supports it, its full sensor size such as 48 MP. The
  24 MP size is never offered because it is only available through deferred
  processing, which RAW capture cannot use.
- The choice is kept as a preference — standard or full — rather than a fixed
  size, so it carries across lenses. Full is selected by default, like the
  system Camera app's ProRAW Max, and lasts for the app session.
- The **2×** crop always captures at the standard 12 MP size, because a larger
  size would only upscale the crop.
- The size is resolved when the photo is taken, from the camera connected at
  that moment, so switching lenses right before pressing the shutter never
  requests a size the new camera lacks.

## Lenses

- A row of lens buttons offers one stop per physical back camera, labeled on
  the system Camera app's scale (for example **0.5×**, **1×**, **3×**, or
  **5×**).
- Each stop captures through its own physical camera rather than a zoomed
  virtual multi-camera device, because the main camera's full 48 MP ProRAW is
  only available from the physical wide camera. The chosen lens is always the
  lens that captures: the telephoto never falls back to a cropped wide camera,
  even near its minimum focus distance.
- Switching to a different camera reconfigures the session, so the preview
  pauses briefly. The preview keeps its portrait rotation across the switch.
- On iPhones whose main camera has a 48 MP sensor, a **2×** stop is added: the
  main camera's center crop, which still yields a full 12 MP photo. It is
  omitted when another camera already covers 2×.
- The session starts at **1×**; the active stop is highlighted.

## Preview, focus, and exposure

- The live preview uses the photo's 3:4 framing and shows exactly the area
  that will be captured.
- Both capture modes show the standard camera feed. Fil applies A11 after
  ProRAW capture, so the saved JPEG and its thumbnail show the grade.
- Tapping the preview focuses and meters at that point and shows a yellow
  focus square that settles in and fades out after about a second. Focus and
  exposure then stay locked until the scene changes significantly, when they
  return to continuous automatic mode at the center.

## Shutter

- The shutter button captures a photo. The volume buttons and, on iPhones that
  have it, Camera Control also capture, on release.
- The shutter follows the camera's readiness: during the brief gap between
  rapid presses it ignores presses without changing appearance; while a long
  capture is gathering frames it is dimmed; while earlier photos are still
  processing it is dimmed and shows a progress indicator.
- Once a capture starts, it is saved even if the capture screen goes away.
- After each capture, the thumbnail at the bottom left shows the newest photo.
- A capture or save failure appears as a short message above the lens row and
  clears after the next successful capture.

## Recent photos

- Tap the bottom-left thumbnail to open a black, full-screen viewer. It shows
  only the most recent 20 successful saves available from this Fil session,
  newest first. It never queries Photos. The list stays fixed while open.
- Swipe horizontally one photo at a time at the initial fit. Pages have a
  16-point gap and reset to fit when they appear. Pinch to zoom up to
  5× while dragging, or double-tap to toggle between fit and 2.5×. Drag a zoomed photo to
  pan. Return to fit to resume paging.
- When zoomed, drag to pan or flick for a short glide with fast deceleration.
  The photo bounces at the edges. Touch to stop the glide or pinch to zoom
  while it is moving.
- Pinching starts from the image's current position when the gesture is
  recognized. Moving the pinch center pans the image. After the pinch,
  drag with one finger to continue panning while zoomed.
- The current photo replaces its thumbnail with a rendition up to 4096 pixels
  on the long edge. The saved file retains its original resolution.
- The bottom counter shows the current position. Close with the top-right
  button or the system zoom transition. Hardware shutter actions are ignored
  while viewing. Closing Fil clears this session history, leaving Photos intact.
