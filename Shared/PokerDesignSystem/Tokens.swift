import SwiftUI

extension Color {
  public static let ds = DSColor()

  fileprivate init(rgb: UInt32) {
    self.init(
      .sRGB,
      red: Double(rgb >> 16) / 255,
      green: Double((rgb >> 8) & 0xff) / 255,
      blue: Double(rgb & 0xff) / 255
    )
  }
}

public struct DSColor: Sendable {
  public let bgBase = Color(rgb: 0x000000)
  public let surface1 = Color(rgb: 0x1A1A1A)
  public let surface2 = Color(rgb: 0x242428)
  public let stroke = Color(rgb: 0x232328)
  public let strokeDivider = Color(rgb: 0x36363D)
  public let handle = Color(rgb: 0x34343B)
  public let textPrimary = Color(rgb: 0xFBFBFB)
  public let textSecondary = Color(rgb: 0x939A9F)
  public let textTertiary = Color(rgb: 0x555658)
  public let textOnLight = Color(rgb: 0x232328)
  public let cardFace = Color(rgb: 0xF9F9FA)
  public let cardInk = Color(rgb: 0x232328)
  public let cardSuitRed = Color(rgb: 0xE34739)
  public let cardBack = Color(rgb: 0x939A9F)
  public let cardBackLine = Color(rgb: 0xFBFBFB)
  public let accentGold = Color(rgb: 0xEEB65E)
  public let accentGreen = Color(rgb: 0x83EEAC)
  public let accentBlue = Color(rgb: 0x60D0FA)
  public let accentYellow = Color(rgb: 0xFEFE7F)
  public let accentVerified = Color(rgb: 0xC9D4F6)
  public let accentLimit = Color(rgb: 0x7D444D)
  public let sliderTickDim = Color(rgb: 0x3D3D40)
  public let medalBronze = Color(rgb: 0xB8794A)
  public let dealerBadge = Color(rgb: 0xFBFBFB)
  public let modeLavenderStart = Color(rgb: 0xECECFD)
  public let modeLavenderEnd = Color(rgb: 0x9F8EE3)
  public let modeMint = Color(rgb: 0xC3DFD1)
  public let modePeach = Color(rgb: 0xF6E9E6)

  public var modeLavender: LinearGradient {
    LinearGradient(colors: [modeLavenderStart, modeLavenderEnd], startPoint: .topLeading, endPoint: .bottomTrailing)
  }
}

extension Font {
  public static let ds = DSFont()
}

public struct DSFont: Sendable {
  // Preserve the reference sizes at the default category while following the system body scale.
  #if os(macOS)
    private static let base: CGFloat = 13
  #else
    private static let base: CGFloat = 17
  #endif

  public let displayBalance = Font.system(.body, weight: .thin).scaled(by: 72 / base).monospacedDigit()
  public let cardRankLarge = Font.system(.body, weight: .light).scaled(by: 44 / base).monospacedDigit()
  public let cardRank = Font.system(.body, weight: .light).scaled(by: 30 / base).monospacedDigit()
  public let titleXL = Font.body.scaled(by: 32 / base)
  public let titleMode = Font.system(.body, weight: .light).scaled(by: 28 / base)
  public let numberLarge = Font.body.scaled(by: 24 / base).monospacedDigit()
  public let title = Font.body.scaled(by: 20 / base)
  public let numberMedium = Font.body.scaled(by: 18 / base).monospacedDigit()
  public let body = Font.body.scaled(by: 17 / base)
  public let callout = Font.body.scaled(by: 15 / base)
  public let bet = Font.system(.body, weight: .medium).scaled(by: 15 / base).monospacedDigit()
  public let overline = Font.body.scaled(by: 14 / base)
  public let caption = Font.body.scaled(by: 13 / base)
}

public enum DS {
  public enum Space {
    public static let s4: CGFloat = 4
    public static let s8: CGFloat = 8
    public static let s12: CGFloat = 12
    public static let s14: CGFloat = 14
    public static let s16: CGFloat = 16
    public static let s20: CGFloat = 20
    public static let s24: CGFloat = 24
    public static let s32: CGFloat = 32
    public static let screen = s20
    public static let gridGap = s14
    static let handOverlap: CGFloat = 30
    static let tileLabels: CGFloat = 2
    static let betInset: CGFloat = 10
  }

  public enum Radius {
    public static let mini: CGFloat = 6
    public static let card: CGFloat = 14
    public static let cardLarge: CGFloat = 20
    public static let control: CGFloat = 22
    public static let tile: CGFloat = 24
    public static let mode: CGFloat = 30
    public static let sheet: CGFloat = 38
    public static let full: CGFloat = 999
  }

  public enum Size {
    public static let minimumTarget: CGFloat = 44
    public static let button: CGFloat = 48
    public static let buttonLarge: CGFloat = 58
    public static let avatar: CGFloat = 44
    public static let icon: CGFloat = 24
    public static let card = CGSize(width: 72, height: 100)
    public static let cardLarge = CGSize(width: 105, height: 144)
    public static let cardMini = CGSize(width: 26, height: 40)
    public static let tileHeight: CGFloat = 140
  }

  public enum Border {
    public static let control: CGFloat = 2
    public static let cardBack: CGFloat = 3
  }

  public enum Opacity {
    public static let folded = 0.2
    public static let cardDim = 0.5
    public static let behindSheet = 0.45
  }

  public enum Shadow {
    public static let cardStack = (color: Color.black.opacity(0.16), radius: CGFloat(14), x: CGFloat(-6))
  }
}
