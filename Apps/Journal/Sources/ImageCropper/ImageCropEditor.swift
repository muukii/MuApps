import SwiftUI

/// The iPhone and iPad surface for editing an `ImageCropSession`.
///
/// Brightroom v5 owns pan and zoom authoring behind a circular presentation
/// mask. `ImageCropSession.renderJPEG()` returns a square JPEG so other UI can
/// choose its own display shape.
public struct ImageCropEditor: View {

  private let session: ImageCropSession

  /// Creates an editor for an existing crop session.
  public init(session: ImageCropSession) {
    self.session = session
  }

  public var body: some View {
    BrightroomImageCropEditor(session: session)
  }
}
