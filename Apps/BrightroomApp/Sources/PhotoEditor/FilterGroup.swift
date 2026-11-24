//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import SwiftUI

/// Presets the filter strip shows together, after a tile with a short title
/// in the group's color.
public struct FilterGroup: Equatable {

  /// The tile's text, two or three characters ("BW").
  public var title: String
  /// Read by VoiceOver and shown as the tile's tooltip ("Black & White").
  public var name: String
  /// The tile's color; the title is black or white, whichever contrasts.
  public var color: Color
  /// The presets, in the order the strip shows them. A selected preset is
  /// written to the feature's `effects.preset`.
  public var filters: [FilterFeature]

  public init(title: String, name: String, color: Color, filters: [FilterFeature]) {
    self.title = title
    self.name = name
    self.color = color
    self.filters = filters
  }
}

extension [FilterGroup] {

  /// The groups the filter strip shows: those that have presets, in order.
  var stripGroups: [FilterGroup] {
    let presets = flatMap(\.filters)
    assert(
      Set(presets.map(\.id)).count == presets.count,
      "Preset ids must be unique across the filter groups: a selection is matched by id"
    )
    return filter { $0.filters.isEmpty == false }
  }

  /// Whether any group holds a preset: the strip, and the item that shows
  /// and hides it, need one.
  var hasFilters: Bool {
    contains { $0.filters.isEmpty == false }
  }
}
