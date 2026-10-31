import SwiftUI
import Viewfinder

/// Fil's capture screen on Viewfinder. The screen owns the camera and says what it captures;
/// every control below finds the camera in the environment and takes no camera parameter.
/// Recent photos stay in memory instead of going to the photo library.
struct FilCameraScreen: View {
  @State private var camera: Camera
  @State private var shots: [CapturedShot] = []
  @State private var showsManualControls = false

  init(source: CameraSource = .automatic) {
    _camera = State(
      initialValue: Camera(
        photo: .appleProRAW(fallback: .heif),
        lenses: .physical(includingCrops: true),
        hardwareControls: [.lensPicker, .exposureBias],
        source: source
      )
    )
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        CaptureOptionsBar()

        CameraPreview(contentMode: .fit) { preview in
          FocusLayer(preview: preview)
        }
        .aspectRatio(3 / 4, contentMode: .fit)
        .overlay(alignment: .bottom) {
          ISORuler()
            .padding(.bottom, 12)
        }

        if showsManualControls {
          ManualControlsPanel()
        }

        LensPicker()

        HStack {
          LastCaptureThumbnail(image: shots.first?.preview)
          Spacer()
          Shutter { state in
            FilShutter(state: state)
          }
          Spacer()
          Toggle("Manual", systemImage: "slider.horizontal.3", isOn: $showsManualControls)
            .toggleStyle(.button)
            .labelStyle(.iconOnly)
        }

        ShotStrip(shots: shots)
      }
      .padding(.horizontal)
      .frame(maxWidth: 560)
      .frame(maxWidth: .infinity)
    }
    // Fil's looks are white on black.
    .background(.black)
    .preferredColorScheme(.dark)
    .camera(camera) { photo in
      shots.insert(CapturedShot(photo), at: 0)
      shots = Array(shots.prefix(12))
    }
    .alertsFailures(of: camera)
  }
}

/// Tap to focus and expose, drawn by the app. It reads and writes the camera from the
/// environment and converts points with the preview's proxy.
private struct FocusLayer: View {
  @Environment(Camera.self) private var camera
  let preview: CameraPreviewProxy

  var body: some View {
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
        .id(focusPoint)
    }
  }
}

private struct FocusSquare: View {
  var body: some View {
    Rectangle()
      .strokeBorder(.yellow, lineWidth: 1.5)
      .frame(width: 72, height: 72)
  }
}

/// A stock `Picker` on the scope's camera: the standard `@Environment` plus `@Bindable`.
private struct LensPicker: View {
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

/// A ruler for ISO over the preview. `Dial(\.exposure.iso)` drives the scope's camera; the look
/// reads only `DialState`, so a preview drives the same look from a literal.
private struct ISORuler: View {
  var body: some View {
    Dial(\.exposure.iso, axis: .horizontal, pointsPerStop: 14) { dial in
      ISORulerLook(dial: dial)
    }
  }
}

private struct ISORulerLook: View {
  let dial: DialState<ISO>

  var body: some View {
    VStack(spacing: 4) {
      Text(dial.isAutomatic ? "AUTO \(dial.control.formatted())" : dial.control.formatted())
        .font(.caption.monospacedDigit().bold())
        .foregroundStyle(dial.isScrubbing ? .yellow : .white)
      Capsule()
        .fill(.white.opacity(0.6))
        .frame(width: 160, height: 2)
        .overlay(alignment: .leading) {
          Capsule().fill(.yellow).frame(width: 2, height: 12).offset(x: 160 * dial.position)
        }
    }
    .padding(8)
    .background(.black.opacity(dial.isScrubbing ? 0.6 : 0.3), in: .capsule)
  }
}

private struct CaptureOptionsBar: View {
  @Environment(Camera.self) private var camera

  var body: some View {
    @Bindable var camera = camera
    HStack {
      Text(camera.photo.format?.displayName ?? "")
        .font(.caption.bold())
        .foregroundStyle(.yellow)
      Spacer()
      Picker("Resolution", selection: $camera.photo.resolution) {
        ForEach(choices, id: \.preference) { choice in
          Text(choice.resolution.label).tag(choice.preference)
        }
      }
      .pickerStyle(.segmented)
      .fixedSize()
    }
  }

  private var choices: [(preference: ResolutionPreference, resolution: PhotoResolution)] {
    let resolutions = camera.photo.resolutions
    guard let smallest = resolutions.first, let largest = resolutions.last else { return [] }
    return smallest == largest ? [(.standard, smallest)] : [(.standard, smallest), (.full, largest)]
  }
}

/// Fil's look. `.busy(.momentarily)` keeps the ready look, so rapid presses never flicker.
private struct FilShutter: View {
  let state: ShutterState

  var body: some View {
    ZStack {
      Circle()
        .strokeBorder(.white, lineWidth: 4)
        .frame(width: 78, height: 78)
      Circle()
        .fill(.white)
        .frame(width: 64, height: 64)
        .opacity(state.isDimmed ? 0.35 : 1)
      if state.showsProgress {
        ProgressView()
          .tint(.black)
      }
    }
    .scaleEffect(state.isPressed ? 0.92 : 1)
    .animation(.snappy, value: state.isPressed)
  }
}

/// The panel reads the camera from the environment and hands each row a plain binding, so a row
/// knows nothing about cameras and previews with `@State`.
private struct ManualControlsPanel: View {
  @Environment(Camera.self) private var camera

  var body: some View {
    @Bindable var camera = camera
    VStack(spacing: 12) {
      ManualControlRow(title: "ISO", control: $camera.exposure.iso)
      ManualControlRow(title: "Shutter", control: $camera.exposure.shutterSpeed)
      ManualControlRow(title: "EV", control: $camera.exposure.bias)
      ManualControlRow(title: "Temperature", control: $camera.whiteBalance.temperature)
      ManualControlRow(title: "Tint", control: $camera.whiteBalance.tint)
      ManualControlRow(title: "Focus", control: $camera.focus)
    }
    .opacity(isCameraControlFullscreen ? 0 : 1)
  }

  /// Camera Control's overlay covers the screen; hide the sliders it duplicates.
  private var isCameraControlFullscreen: Bool {
    switch camera.hardwareControlsAppearance {
    case .fullscreen: true
    case .inactive, .active: false
    }
  }
}

private struct ManualControlRow<Parameter: CameraParameter>: View {
  let title: String
  @Binding var control: ManualControl<Parameter>

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(title)
        Spacer()
        Text(control.formatted())
          .monospacedDigit()
        if control.supportsAutomatic {
          Toggle("Auto", isOn: $control.isAutomatic)
            .toggleStyle(.button)
        }
      }
      Slider(value: $control.position)
        .disabled(control.isAdjustable == false)
    }
  }
}

private struct LastCaptureThumbnail: View {
  let image: Image?

  var body: some View {
    RoundedRectangle(cornerRadius: 8)
      .fill(.gray.opacity(0.3))
      .overlay { image?.resizable().scaledToFill() }
      .frame(width: 48, height: 48)
      .clipShape(.rect(cornerRadius: 8))
  }
}

#Preview("Fil shutter states") {
  HStack(spacing: 24) {
    FilShutter(state: ShutterState(phase: .ready))
    FilShutter(state: ShutterState(phase: .busy(.momentarily)))
    FilShutter(state: ShutterState(phase: .busy(.waitingForCapture)))
    FilShutter(state: ShutterState(phase: .busy(.processing), photosInFlight: 2))
  }
  .padding()
  .background(.black)
}

#Preview("Manual ISO row") {
  @Previewable @State var iso = ManualControl(value: ISO(400), range: ISO(32)...ISO(3200))
  ManualControlRow(title: "ISO", control: $iso)
    .padding()
}

#Preview("ISO ruler look, scrubbable with no camera") {
  @Previewable @State var iso = ManualControl(
    value: ISO(400),
    range: ISO(32)...ISO(3200),
    isAutomatic: true
  )
  Dial($iso, axis: .horizontal, pointsPerStop: 14) { dial in
    ISORulerLook(dial: dial)
  }
  .padding()
  .background(.black)
}

#Preview("Environment-bound controls on a simulated camera") {
  VStack {
    LensPicker()
    ISORuler()
    ManualControlsPanel()
  }
  .camera(Camera(lenses: .physical(), source: .simulated(CameraSimulation())))
}

#Preview("Fil, simulated camera") {
  FilCameraScreen(source: .simulated(CameraSimulation()))
}
