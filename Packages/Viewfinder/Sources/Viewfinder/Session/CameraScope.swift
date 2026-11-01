import AVKit
import SwiftUI
import os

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
  /// The camera runs while the view is on screen. When the view disappears, the session stops
  /// after a start still in flight and after every photo that began has reached `onCapture`.
  ///
  /// - Parameters:
  ///   - allowsCapture: The app's own gate. Pressing is ignored while it's false and
  ///     `shutter.phase` reads `.unavailable`.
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

@MainActor
func reportMissingScope(_ part: String) {
  #if DEBUG
  guard reportedMissingScopeParts.insert(part).inserted else { return }
  Logger(subsystem: "app.muukii.viewfinder", category: "Scope")
    .fault("\(part, privacy: .public) has no camera. Add .camera(_:) to an ancestor, or .environment(camera) in a preview.")
  #endif
}

#if DEBUG
@MainActor private var reportedMissingScopeParts: Set<String> = []
#endif
