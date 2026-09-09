//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// An organizational destination for imported LUTs and linked folders.
///
/// Collection membership controls library management and candidate lists. It
/// does not assign a color-space contract or restrict how a LUT is rendered.
nonisolated enum LUTCollection: String, CaseIterable, Codable, Sendable {
  case base
  case look

  var title: LocalizedStringResource {
    switch self {
    case .base: "Base LUTs"
    case .look: "Look LUTs"
    }
  }

  var other: Self {
    switch self {
    case .base: .look
    case .look: .base
    }
  }

  var moveActionTitle: LocalizedStringResource {
    switch self {
    case .base: "Move to Base LUTs"
    case .look: "Move to Look LUTs"
    }
  }

  /// Maps an editor position to its default candidate collection only.
  init(role: ColorGradeLUTRole) {
    switch role {
    case .base: self = .base
    case .look: self = .look
    }
  }
}
