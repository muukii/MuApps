//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Synchronization

/// Provides a stable snapshot for each composition request, even if an
/// edit arrives while an earlier frame is still being evaluated.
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
