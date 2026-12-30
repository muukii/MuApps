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
}

/// Divides the editor among the video, the Videos filmstrip, and the panel.
///
/// One layout serves both placements so the player keeps its identity, and
/// keeps playing, while an iPhone Duo folds.
nonisolated struct EditorRegionLayout: Layout {

  enum Region {
    case video
    case filmstrip
    case panel
  }

  struct Frames: Equatable {
    var video: CGRect
    var filmstrip: CGRect
    var panel: CGRect
  }

  let placement: EditorPanelPlacement
  /// Whether a panel below the video takes more than its usual share.
  let isPanelExpanded: Bool

  func sizeThatFits(
    proposal: ProposedViewSize,
    subviews: Subviews,
    cache: inout ()
  ) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }

  func placeSubviews(
    in bounds: CGRect,
    proposal: ProposedViewSize,
    subviews: Subviews,
    cache: inout ()
  ) {
    let filmstrip = subviews.first {
      $0[EditorRegionKey.self] == .filmstrip
    }
    let frames = frames(in: bounds.size) { width in
      filmstrip?.sizeThatFits(.init(width: width, height: nil)).height ?? 0
    }

    for subview in subviews {
      let frame: CGRect
      switch subview[EditorRegionKey.self] {
      case .video: frame = frames.video
      case .filmstrip: frame = frames.filmstrip
      case .panel: frame = frames.panel
      }
      subview.place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
        proposal: ProposedViewSize(frame.size)
      )
    }
  }

  /// - Parameter filmstripHeight: The height the filmstrip needs at a width,
  ///   or zero while it is hidden.
  func frames(
    in size: CGSize,
    filmstripHeight: (CGFloat) -> CGFloat
  ) -> Frames {
    switch placement {
    case .below:
      let filmstripHeight = filmstripHeight(size.width)
      let available = max(size.height - filmstripHeight, 0)
      let panelHeight =
        isPanelExpanded
        // Keeps the video in view above the list on every window height.
        ? min(416, size.height * 0.6)
        : max(min(available / 2, available - 128), 0)
      let videoHeight = max(available - panelHeight, 0)
      return Frames(
        video: CGRect(x: 0, y: 0, width: size.width, height: videoHeight),
        filmstrip: CGRect(
          x: 0,
          y: videoHeight,
          width: size.width,
          height: filmstripHeight
        ),
        panel: CGRect(
          x: 0,
          y: videoHeight + filmstripHeight,
          width: size.width,
          height: panelHeight
        )
      )

    case .beside:
      let panelWidth = min(max(size.width * 0.475, 320), 440)
      let mediaWidth = size.width - panelWidth
      let filmstripHeight = filmstripHeight(mediaWidth)
      let videoHeight = max(size.height - filmstripHeight, 0)
      return Frames(
        video: CGRect(x: 0, y: 0, width: mediaWidth, height: videoHeight),
        filmstrip: CGRect(
          x: 0,
          y: videoHeight,
          width: mediaWidth,
          height: filmstripHeight
        ),
        panel: CGRect(x: mediaWidth, y: 0, width: panelWidth, height: size.height)
      )
    }
  }
}

nonisolated private struct EditorRegionKey: LayoutValueKey {
  static let defaultValue: EditorRegionLayout.Region = .video
}

extension View {

  func editorRegion(_ region: EditorRegionLayout.Region) -> some View {
    layoutValue(key: EditorRegionKey.self, value: region)
  }
}
