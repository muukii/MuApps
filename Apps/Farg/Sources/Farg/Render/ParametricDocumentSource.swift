//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import Synchronization

/// Supplies one coherent parametric document to each Preview frame evaluation.
///
/// The app-owned Metal renderer keeps one source while recipe edits replace the
/// stored value. A cached player frame can therefore observe the latest authored
/// parameters without replacing the item, moving the playhead, or waiting for a
/// new video-composition request. The complete-render helper also uses this type
/// when a test or offline caller evaluates the older combined composition path.
nonisolated final class ParametricDocumentSource: Sendable {

  private let storage: Mutex<EditingDocument>

  /// Creates a source containing the document used by the next frame request.
  init(document: EditingDocument) {
    self.storage = Mutex(document)
  }

  /// Returns one stable document value for the duration of a frame evaluation.
  func snapshot() -> EditingDocument {
    storage.withLock { document in
      document
    }
  }

  /// Replaces the document consumed by subsequent frame requests.
  func update(document: EditingDocument) {
    storage.withLock { storedDocument in
      storedDocument = document
    }
  }
}
