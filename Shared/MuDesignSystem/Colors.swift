import SwiftUI

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

extension Color {

  /// Creates a color that resolves to `light` in light appearance and `dark`
  /// in dark appearance.
  public init(light: Color, dark: Color) {
    #if canImport(UIKit)
      self.init(
        uiColor: UIColor { traits in
          switch traits.userInterfaceStyle {
          case .dark:
            return UIColor(dark)
          default:
            return UIColor(light)
          }
        }
      )
    #elseif canImport(AppKit)
      self.init(
        nsColor: NSColor(name: nil) { appearance in
          switch appearance.bestMatch(from: [.aqua, .darkAqua]) {
          case .darkAqua:
            return NSColor(dark)
          default:
            return NSColor(light)
          }
        }
      )
    #endif
  }
}

public enum MuColors {
  public static let primary = Color.accentColor
  public static let secondary = Color.secondary
  #if canImport(UIKit)
    public static let background = Color(uiColor: .systemBackground)
  #elseif canImport(AppKit)
    public static let background = Color(nsColor: .windowBackgroundColor)
  #endif
}
