import SwiftUI
import Viewfinder

/// Journal's capture screen on Viewfinder: preview, flip, shutter, and status handling. Photos
/// land in a thumbnail strip instead of Journal's callback.
struct PhotoCaptureView: View {
  @State private var camera: Camera
  @State private var shots: [CapturedShot] = []

  init(source: CameraSource = .automatic) {
    _camera = State(initialValue: Camera(photo: .jpeg(quality: 0.9), source: source))
  }

  var body: some View {
    VStack(spacing: 0) {
      ZStack(alignment: .bottom) {
        switch camera.status {
        case .available:
          CameraPreview(contentMode: .fill)
          HStack(spacing: 40) {
            if camera.canFlip {
              Button("Flip Camera", systemImage: "arrow.triangle.2.circlepath.camera") {
                camera.position.flip()
              }
              .labelStyle(.iconOnly)
              .font(.title2)
              .foregroundStyle(.white)
            }
            Shutter { state in
              JournalShutter(state: state)
            }
          }
          .padding(.bottom, 32)
        case .accessDenied:
          ContentUnavailableView(
            "Camera Access Is Off",
            systemImage: "camera",
            description: Text("Allow camera access in Settings.")
          )
        case .unavailable(.noCamera):
          ContentUnavailableView("No Camera", systemImage: "camera")
        case .unavailable(.configurationFailed(let message)):
          ContentUnavailableView(
            "Camera Failed",
            systemImage: "camera",
            description: Text(message)
          )
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(.black)
      .clipped()

      ShotStrip(shots: shots)
    }
    .camera(camera) { photo in
      shots.insert(CapturedShot(photo), at: 0)
    }
    .alertsFailures(of: camera)
  }
}

private struct JournalShutter: View {
  let state: ShutterState

  var body: some View {
    Circle()
      .fill(.white)
      .frame(width: 72, height: 72)
      .opacity(state.isDimmed ? 0.4 : 1)
      .scaleEffect(state.isPressed ? 0.92 : 1)
      .animation(.snappy, value: state.isPressed)
  }
}

#Preview("Journal shutter states") {
  HStack(spacing: 24) {
    JournalShutter(state: ShutterState(phase: .ready))
    JournalShutter(state: ShutterState(phase: .ready, isPressed: true))
    JournalShutter(state: ShutterState(phase: .busy(.processing), photosInFlight: 1))
  }
  .padding()
  .background(.black)
}

#Preview("Simple, simulated camera") {
  PhotoCaptureView(source: .simulated(CameraSimulation()))
}
