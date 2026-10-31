import AVKit
import SwiftUI
import os

// The session layer. A `.camera` modifier makes its view the camera's screen. While the view is
// mounted the camera runs: the scope requests authorization, discovers devices, configures and
// starts the session, puts the camera in the environment for every view below, routes Camera
// Control, the volume buttons, and AirPods presses into the shutter, and delivers each photo to
// `onCapture`. When the view disappears the session stops, after any start still in flight and
// after photos that already began have delivered.
extension View {
  /// A preview-only screen: the camera runs and the parts work, but the shutter is
  /// `.unavailable`. Onboarding previews and scanners.
  public func camera(_ camera: Camera) -> some View {
    camera.deliver = nil
    return modifier(CameraScopeModifier(camera: camera, allowsCapture: false))
  }

  /// A photo screen. The shutter takes a photo when a press ends, from the screen, Camera
  /// Control, or the volume buttons, following the photo output's readiness.
  ///
  /// - Parameters:
  ///   - allowsCapture: The app's own gate, such as Fil's Photos access. Pressing is ignored
  ///     while it's false and `shutter.phase` reads `.unavailable`.
  ///   - onCapture: Runs on the main actor for each photo in an unstructured task, so an async
  ///     save finishes even if the screen closes meanwhile.
  public func camera(
    _ camera: Camera,
    allowsCapture: Bool = true,
    onCapture: @escaping @MainActor (Photo) async -> Void
  ) -> some View {
    camera.deliver = onCapture
    return modifier(CameraScopeModifier(camera: camera, allowsCapture: allowsCapture))
  }
}

struct CameraScopeModifier: ViewModifier {
  let camera: Camera
  let allowsCapture: Bool

  func body(content: Content) -> some View {
    content
      .environment(camera)
      .task(id: ObjectIdentifier(camera)) { await camera.run() }
      .onChange(of: allowsCapture, initial: true) { camera.allowsCapture = allowsCapture }
      .modifier(HardwareShutterEvents(camera: camera))
  }
}

/// Camera Control, the volume buttons, and AirPods stem clicks, routed into the same press state
/// machine as the on-screen shutter. Installed by the scope, so hardware presses keep working
/// while Camera Control's fullscreen appearance hides the on-screen shutter.
struct HardwareShutterEvents: ViewModifier {
  let camera: Camera

  func body(content: Content) -> some View {
    #if os(iOS)
    // `isEnabled` follows whether the camera can respond at all (never readiness), so the
    // volume buttons go back to changing volume exactly when the camera stops listening.
    content.onCameraCaptureEvent(isEnabled: camera.respondsToHardwareButtons) { event in
      switch event.phase {
      case .began:
        camera.receive(.press(.hardware))
      case .ended:
        camera.receive(.release(.hardware))
      case .cancelled:
        camera.receive(.cancel(.hardware))
      @unknown default:
        camera.receive(.cancel(.hardware))
      }
    }
    #else
    content
    #endif
  }
}

/// Reports a part placed outside every `.camera` scope, once per part type, as a runtime issue in
/// debug builds. The part still renders, as an unavailable camera.
@MainActor
func reportMissingScope(_ part: String) {
  #if DEBUG
  guard reportedMissingScopeParts.insert(part).inserted else { return }
  Logger(subsystem: "app.muukii.viewfinder", category: "Scope")
    .fault("\(part, privacy: .public) has no camera. Add .camera(_:) to an ancestor, or .environment(camera) in a preview.")
  #endif
}

@MainActor private var reportedMissingScopeParts: Set<String> = []
