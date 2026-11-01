import Observation

@MainActor
@Observable
final class PreviewSource {
  var content: PreviewContent?
}
