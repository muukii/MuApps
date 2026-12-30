//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import SwiftUI

/// Where the editor puts its controls relative to the video.
nonisolated enum EditorPanelPlacement: Equatable {

  /// The controls sit under the video, as on iPhone and a closed iPhone Duo.
  case below
  /// The controls sit beside the video, as on an open iPhone Duo.
  case beside

  /// Follows the space the editor has, never the device it runs on.
  init(size: CGSize) {
    self = size.width >= 640 && size.width > size.height ? .beside : .below
  }

  /// Switching between these keeps the player's identity, so it keeps playing
  /// while an iPhone Duo folds.
  var layout: AnyLayout {
    switch self {
    case .below:
      return AnyLayout(VStackLayout(spacing: 0))
    case .beside:
      return AnyLayout(HStackLayout(spacing: 0))
    }
  }
}
