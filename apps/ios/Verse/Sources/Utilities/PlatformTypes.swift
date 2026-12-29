//
//  PlatformTypes.swift
//  Verse
//
//  Spellings for the few UIKit / AppKit types that shared code passes around,
//  so views can stay platform-neutral above their representable boundary.
//

import SwiftUI

#if os(macOS)
import AppKit

typealias PlatformFont = NSFont
typealias PlatformColor = NSColor
typealias PlatformImage = NSImage

extension PlatformColor {
  /// Primary text color.
  static var primaryText: NSColor { .labelColor }
  /// Secondary text color.
  static var secondaryText: NSColor { .secondaryLabelColor }
  /// The app's accent color from the asset catalog.
  static var appAccent: NSColor { NSColor(named: "AccentColor") ?? .controlAccentColor }
}

#else
import UIKit

typealias PlatformFont = UIFont
typealias PlatformColor = UIColor
typealias PlatformImage = UIImage

extension PlatformColor {
  /// Primary text color.
  static var primaryText: UIColor { .label }
  /// Secondary text color.
  static var secondaryText: UIColor { .secondaryLabel }
  /// The tint of the view the color renders in, which is the app accent color.
  static var appAccent: UIColor { .tintColor }
}
#endif

// MARK: - Semantic Background Colors

extension Color {
  /// Background of primary content (`systemBackground` on iOS).
  static var contentBackground: Color {
    #if os(macOS)
    Color(nsColor: .textBackgroundColor)
    #else
    Color(.systemBackground)
    #endif
  }

  /// Fill for cards and bubbles over primary content
  /// (`secondarySystemBackground` on iOS).
  static var secondaryContentBackground: Color {
    #if os(macOS)
    Color(nsColor: .secondarySystemFill)
    #else
    Color(.secondarySystemBackground)
    #endif
  }

  /// Background behind grouped content (`systemGroupedBackground` on iOS).
  static var groupedBackground: Color {
    #if os(macOS)
    Color(nsColor: .windowBackgroundColor)
    #else
    Color(.systemGroupedBackground)
    #endif
  }

  /// Fill for groups over a grouped background
  /// (`secondarySystemGroupedBackground` on iOS).
  static var secondaryGroupedBackground: Color {
    #if os(macOS)
    Color(nsColor: .controlBackgroundColor)
    #else
    Color(.secondarySystemGroupedBackground)
    #endif
  }
}
