# Mood Specification

## Camera

Mood opens directly into a full-screen, portrait camera on iPhone. The capture
screen and rendering pipeline are shared with [Färg](../../../Farg/ios/docs/SPECIFICATION.md#camera).
Mood has no editor, close button, or LUT management screen.

- **Video** is selected at launch. Hold the red shutter, Camera Control, or a
  volume button to record and release to finish. Holds shorter than 0.5 seconds
  are discarded. VoiceOver activation toggles recording.
- The top capsule shows **Apple Log 2**, **Apple Log**, or **Standard** according
  to camera support and displays elapsed time while recording. Videos follow
  the phone's orientation even though the interface stays portrait.
- The microphone is off on first launch. Enabling it requests microphone access.
  If access is denied, recording continues without audio. Mood remembers the
  microphone preference between launches.
- Switching to **Photo** preserves framing and the preview. Tap the white
  shutter or release a hardware capture button to save a JPEG from the current
  video frame at its original resolution.
- If camera access is denied, **Open Settings** opens the system settings.
  A device without a usable camera displays **Camera unavailable**.

## Looks

- Tap **LUT Preview** to compare **Original**, **Rec.709**, and the bundled
  Looks using one camera frame. Tap a choice to update the live preview.
  Selection stays locked during recording, clip finalization, and photo saves.
- **A_249** is the first Look after **Rec.709**. Its 65³ LUT takes DaVinci
  Wide Gamut / Intermediate input. Preview, photo, and movie rendering
  currently treat its output as Rec.709 / Gamma 2.4.
- **Amber** (warm), **Tide** (cool), and **Silver** (monochrome) remain
  available as sample Looks. All four Looks work offline. Färg's imported
  LUTs and settings stay separate.
- Mood starts with **Original** and restores the last selection on later
  launches. If the selected Look is unavailable, the camera reverts to
  **Original** and shows an alert.

## Saving to Photos

Mood requests add-only Photos access once the camera preview is running.
Without permission, **Open Settings** replaces the shutter and hardware
capture is disabled. Users can still compare Looks. Mood processes captures
on the device.

| Preview | Video | Photo |
| --- | --- | --- |
| Original | Original clip | Ungraded JPEG |
| Rec.709 | Original clip | Rec.709 JPEG |
| Look | Original clip and a separate HEVC copy with the Look | JPEG with the Look |

The original video saves first. Each Look copy uses the Look selected for
that recording, even if a different Look is selected for the next clip. A
failed Look save leaves the original intact. If the original fails to save,
Mood keeps the unsaved recording for the current camera session.
**Retry Save** retries pending originals
and their captured Looks. Quitting Mood ends the session and loses unsaved
recordings. After a successful save only the latest thumbnail and the session
count remain on screen.
