//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Synchronization

/// Supplies one coherent frame feature to each Preview frame evaluation.
///
/// The app-owned Metal renderer keeps one source while recipe edits replace the
/// stored value. A cached player frame can therefore observe the latest authored
/// parameters without replacing the item, moving the playhead, or waiting for a
/// new video-composition request. The complete-render helper also uses this type
/// when a test or offline caller evaluates the older combined composition path.
nonisolated final class FrameFeatureSource: Sendable {

  private let storage: Mutex<FargFrameFeature>

  /// Creates a source containing the feature used by the next frame request.
  init(feature: FargFrameFeature) {
    self.storage = Mutex(feature)
  }

  /// Returns one stable feature value for the duration of a frame evaluation.
  func snapshot() -> FargFrameFeature {
    storage.withLock { feature in
      feature
    }
  }

  /// Replaces the feature evaluated by subsequent frame requests.
  func update(feature: FargFrameFeature) {
    storage.withLock { storedFeature in
      storedFeature = feature
    }
  }
}
