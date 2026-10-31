import Observation

/// What `CameraPreview` attaches to: the session for the layer and the identity of the connected
/// device (to rebuild the preview rotation coordinator), published only after configuration.
@MainActor
@Observable
final class PreviewSource {
  var content: PreviewContent?

  var isConfigured: Bool {
    content != nil
  }
}
