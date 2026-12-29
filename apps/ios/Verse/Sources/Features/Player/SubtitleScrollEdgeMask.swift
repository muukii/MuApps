import VerseLibrary
//
//  SubtitleScrollEdgeMask.swift
//  YouTubeSubtitle
//

import ScrollEdgeEffect
import SwiftUI

// MARK: - Subtitle Scroll Edge Mask

/// Shared edge-mask configuration for scrollable subtitle readers.
enum SubtitleScrollEdgeMask {
  /// Edges that should fade for vertical subtitle content.
  static let edges: Edge.Set = [.top, .bottom]

  /// Distance in points over which subtitle content fades into the player surface.
  static let length: CGFloat = 40

  /// Distance from an edge that still counts as being scrolled to that edge.
  static let threshold: CGFloat = 1

  /// Animation used when a fade appears or disappears at a scroll boundary.
  static let animation: Animation? = .spring
}
