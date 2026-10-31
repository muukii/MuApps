# Viewfinder

Viewfinder runs the camera behind a SwiftUI photo screen and leaves every pixel to you. You draw
the preview frame, the shutter, and the dials. Viewfinder makes them behave like a camera's: the
shutter follows the photo output's readiness, a dial snaps to third stops, and a tap focuses on
the part of the sensor under the finger.

It supports iOS 26.1 and later and macOS 26 and later. In the Simulator and in Xcode previews,
the same code runs a simulated camera that shows a moving test pattern and delivers photos
rendered from it.

## Take a photo

A screen needs a `Camera` in `@State`, the `.camera(_:onCapture:)` modifier, and the parts it
shows.

```swift
import SwiftUI
import Viewfinder

struct CaptureScreen: View {
  @State private var camera = Camera(photo: .jpeg(quality: 0.9))
  let onCapture: (Data) -> Void

  var body: some View {
    ZStack(alignment: .bottom) {
      CameraPreview(contentMode: .fill)
      Shutter { state in
        Circle()
          .fill(.white)
          .frame(width: 72, height: 72)
          .opacity(state.isDimmed ? 0.4 : 1)
          .scaleEffect(state.isPressed ? 0.92 : 1)
      }
      .padding(.bottom, 32)
    }
    .camera(camera) { photo in
      guard let data = try? photo.data() else { return }
      onCapture(data)
    }
  }
}
```

Creating a `Camera` starts nothing. The `.camera` modifier runs it while the view is on screen.
The modifier asks for camera access, configures the session, and stops the session when the view
goes away. It also puts the camera in the environment, which is how `CameraPreview` and `Shutter`
find it. Each photo arrives in the closure on the main actor, even when the screen closed before
the photo finished processing.

On iOS, the volume buttons, Camera Control, and AirPods stem presses take photos through the same
shutter as the screen. The first source to press owns the press until it ends, so a volume press
can't take a photo while a finger holds the on-screen shutter.

Use `.camera(camera)` without a closure for a screen that only shows the preview, such as an
onboarding step. The shutter is then `.unavailable`.

## Choose the photo format

Pass `PhotoOptions` to the camera's initializer:

- `.heif` is the default.
- `.jpeg(quality:)` writes the orientation as an EXIF tag instead of redrawing the pixels.
- `.appleProRAW(fallback:)` captures a DNG with a full-size embedded preview, or the fallback
  format on a device without Apple ProRAW. Read `camera.photo.format` for the format the device
  delivers.

For a per-photo setting the presets don't cover, such as `metadata` with the location, set
`customizeSettings`. It receives each press's `AVCapturePhotoSettings` on the main actor after
Viewfinder fills in the format. Viewfinder resolves the flash and the size again against the
connected lens at capture, so changes to those two don't survive. Depth, Live Photos, and constant
color need the photo output configured for them, which Viewfinder doesn't do, so enabling them
there throws.

Set `camera.photo.resolution` to `.standard` (about 12 MP) or `.full`. Viewfinder resolves the
preference against the lens connected when the press reaches the photo output, so a lens tapped
just before the shutter decides the size. To label a picker's choices, call
`camera.photo.resolution(for:)`, which returns the size each preference takes on the connected
lens. On a lens with one size, both preferences return the same size.

## Keep or move the file

A `Photo` is a file on disk plus its `format`, its `pixelSize`, and a small upright `preview`
image. The file lives as long as `photo.file`, a `CapturedFile`. When the last reference to it goes
away, Viewfinder deletes the file, so a dropped photo can't leak a 75 MB DNG.

To keep a photo, move the file before you release it. This example moves it into Photos:

```swift
func save(_ photo: Photo) async throws {
  let url = photo.file.url
  try await PHPhotoLibrary.shared().performChanges {
    let options = PHAssetResourceCreationOptions()
    options.shouldMoveFile = true
    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: options)
  }
  withExtendedLifetime(photo.file) {}
}
```

The `withExtendedLifetime` call keeps the file until the move finishes.

## Draw the shutter

`Shutter` tracks the press, takes the photo, makes itself a button for VoiceOver ("Take Photo"),
and plays a light impact at each exposure. Your look receives a `ShutterState`:

- `isDimmed` follows Apple's readiness guidance. It is true while the camera waits for a capture
  or processes one, and false between rapid presses so the shutter doesn't flicker.
- `showsProgress` is true while the camera processes a photo.
- `isPressed` is true while any source holds the press, so the on-screen shutter also animates
  for a volume press.
- `captureCount` increases at each exposure. Use it as an animation trigger.
- `isIdle` is true when nothing is pressed and no photo is in flight, so the screen can close.

To stop capture, pass `allowsCapture: false` to `.camera`, not `.disabled` to `Shutter`. The
hardware buttons follow `allowsCapture` too.

To take a photo from code, such as a self-timer or an App Intent, call
`camera.activateShutter()`.

## Show status and failures

Switch on `camera.status` to choose what the screen shows:

```swift
switch camera.status {
case .available:
  CameraPreview(contentMode: .fill)
case .accessDenied:
  ContentUnavailableView("Camera Access Is Off", systemImage: "camera")
case .unavailable:
  ContentUnavailableView("No Camera", systemImage: "camera")
}
```

A failure that doesn't stop the camera, such as a failed capture, goes to `camera.failure`. Show it
in an alert and set it to `nil` to dismiss it.

To ask for camera access before the capture screen, for example during onboarding, call
`CameraAuthorization.request()`.

## Switch lenses

`camera.lenses` lists the lenses at the current position in zoom order, each labeled the way the
Camera app labels it ("0.5×", "1×", "2×"). Set `camera.lens` to switch. Choose which lenses exist
with the `lenses` argument of the initializer:

- `.wide` offers the wide camera at each position.
- `.physical(includingCrops:)` offers every physical camera, plus a 2× crop of the main camera
  when it has 40 MP or more and no camera sits at 2×. Each lens is a physical camera, so Apple
  ProRAW captures at the lens's full resolution.

To switch between the front and back cameras, check `camera.canFlip` and call
`camera.position.flip()`.

## Add manual controls

`camera.exposure`, `camera.whiteBalance`, `camera.focus`, and `camera.zoom` hold `ManualControl`
values. A `ManualControl` has the `value` to show, an `isAutomatic` toggle, the device's `range`,
and its live `reading`. Writing `value` takes the parameter out of automatic, the way dragging a
slider does in a pro camera app.

Bind a stock control to `position`, which maps the range onto a perceptual scale from 0 to 1. ISO
and shutter speed are logarithmic, so equal slider steps are equal stops.

```swift
Slider(value: $camera.exposure.iso.position)
Toggle("Auto ISO", isOn: $camera.exposure.iso.isAutomatic)
```

The two exposure toggles together choose the exposure program, which `camera.exposure.program`
reads and writes:

```swift
camera.exposure.program = .shutterPriority(ShutterSpeed(1 / 250))
```

While both ISO and shutter speed are manual, `camera.exposure.bias` turns into a read-only light
meter. Its `availability` is then `.metering`, and `isAdjustable` is false.

On a Mac, the manual controls report `.unsupported`, because AVFoundation offers custom exposure,
white balance, and lens position only on iOS.

For a ruler or a wheel, use `Dial`. It walks the parameter's stops as the finger drags, plays a
selection haptic at each stop, and works as an adjustable element in VoiceOver:

```swift
Dial(\.exposure.iso, pointsPerStop: 14) { dial in
  Text(dial.value.formatted())
    .foregroundStyle(dial.isScrubbing ? .yellow : .white)
}
```

## Focus where the person taps

`CameraPreview` lays out its overlay in the preview's coordinates and passes it a
`CameraPreviewProxy`, which converts between view points and device points:

```swift
CameraPreview(contentMode: .fit) { preview in
  Color.clear
    .contentShape(.rect)
    .onTapGesture { location in
      if let point = preview.devicePoint(from: location) {
        camera.focusPoint = point
      }
    }
  if let focusPoint = camera.focusPoint {
    FocusSquare()
      .position(preview.viewPoint(from: focusPoint))
  }
}
```

`devicePoint(from:)` returns `nil` for a tap on a letterbox bar. When the scene changes after a
tap, the camera returns to continuous autofocus and sets `focusPoint` back to `nil`, so the focus
square disappears at the same moment.

## Build controls in other views

Any view below the `.camera` modifier reads the camera from the environment:

```swift
struct LensPicker: View {
  @Environment(Camera.self) private var camera

  var body: some View {
    @Bindable var camera = camera
    Picker("Lens", selection: $camera.lens) {
      ForEach(camera.lenses) { lens in
        Text(lens.label).tag(Optional(lens))
      }
    }
    .pickerStyle(.segmented)
  }
}
```

`CameraPreview`, `Shutter`, and `Dial` placed outside every `.camera` modifier render as an
unavailable camera and report a runtime issue in debug builds.

## Use Camera Control

To put controls on Camera Control (iPhone 16 and later), list them in the initializer, in the
order they appear:

```swift
Camera(photo: .appleProRAW(fallback: .heif), hardwareControls: [.lensPicker, .exposureBias])
```

Each one stays in sync with the on-screen control of the same name. When Camera Control shows its
full-screen overlay, `camera.hardwareControlsAppearance` is `.fullscreen`. Hide the sliders the
overlay duplicates.

## Preview looks without a camera

Looks take plain values, so `#Preview` builds your looks from literals:

```swift
#Preview {
  @Previewable @State var iso = ManualControl(value: ISO(400), range: ISO(32)...ISO(3200))
  VStack {
    ShutterLook(state: ShutterState(phase: .busy(.processing), photosInFlight: 2))
    Dial($iso) { dial in RulerLook(dial: dial) }
  }
}
```

`Dial($control)` drives a binding and needs no camera. For a whole screen, pass
`source: .simulated(CameraSimulation())` to the camera, or rely on `.automatic`, which picks the
simulated camera in the Simulator and in previews.

## Change Viewfinder

Before you change the package, read [How Viewfinder works](ARCHITECTURE.md). Run the tests from
the package directory:

```bash
cd Packages/Viewfinder
swift test
```
