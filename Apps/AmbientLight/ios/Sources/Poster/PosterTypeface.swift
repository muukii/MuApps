import CoreGraphics
import CoreText
import Foundation
import UIKit

/// The voices of San Francisco a poster can be set in.
nonisolated enum PosterTypeface: String, CaseIterable, Identifiable {
  /// Wide and calm, close to the type of the app.
  case expanded
  /// Tall and heavy, seen before the light.
  case compressed
  /// A hairline that leaves the light in charge.
  case thin

  var id: Self { self }

  var title: LocalizedStringResource {
    switch self {
    case .expanded: "Expanded"
    case .compressed: "Compressed"
    case .thin: "Thin"
    }
  }

  /// The type of the headline, before it takes its size from the layout.
  var display: PosterFace {
    switch self {
    case .expanded: PosterFace(size: 100, leading: 100, weight: 430, width: 132, tracking: -3)
    case .compressed:
      PosterFace(
        size: 100, leading: 84, weight: 800, width: 48, tracking: 0, hasOpenFour: false)
    case .thin: PosterFace(size: 100, leading: 98, weight: 110, width: 100, tracking: -4)
    }
  }

  /// How narrow and how wide a headline may get to fill its measure.
  var displayWidths: ClosedRange<CGFloat> {
    switch self {
    case .expanded: 100...150
    case .compressed: 30...80
    case .thin: 80...125
    }
  }

  /// The weight of digits that the light is seen through. Hairlines would leave none of it.
  var windowWeight: CGFloat {
    switch self {
    case .expanded: 650
    case .compressed: 1_000
    case .thin: 300
    }
  }

  /// The one size of small type. All three look equally large.
  var small: PosterFace {
    switch self {
    case .expanded: PosterFace(size: 19, leading: 24, weight: 510, width: 108, tracking: 0)
    case .compressed:
      PosterFace(
        size: 22, leading: 26, weight: 600, width: 62, tracking: 0.35, hasOpenFour: false)
    case .thin: PosterFace(size: 20, leading: 24, weight: 400, width: 100, tracking: 0)
    }
  }
}

// MARK: - Choice

nonisolated extension PosterTypeface {

  private static func storageKey(of style: PosterStyle) -> String {
    "posterTypeface.\(style.rawValue)"
  }

  /// The one chosen last for a layout.
  static func saved(for style: PosterStyle) -> PosterTypeface {
    UserDefaults.standard.string(forKey: storageKey(of: style)).flatMap(PosterTypeface.init)
      ?? style.initialTypeface
  }

  func save(for style: PosterStyle) {
    UserDefaults.standard.set(rawValue, forKey: Self.storageKey(of: style))
  }
}

nonisolated extension PosterStyle {

  /// Heavy type where it carries the sheet, hairlines beside circles, and wide type where
  /// it is one part among others.
  fileprivate var initialTypeface: PosterTypeface {
    switch self {
    case .plate, .band, .hour, .horizon, .window, .spine: .compressed
    case .disc, .half, .day: .thin
    case .corner, .slit, .quarters: .expanded
    }
  }
}

// MARK: - Face

/// San Francisco at one point of its design space.
nonisolated struct PosterFace {

  var size: CGFloat
  var leading: CGFloat
  let weight: CGFloat
  var width: CGFloat
  var tracking: CGFloat
  /// Its diagonal ends in the air. Heavy, narrow digits look firmer with the closed one.
  var hasOpenFour = true

  var capHeight: CGFloat { CTFontGetCapHeight(font) }

  func scaled(by factor: CGFloat) -> PosterFace {
    var face = self
    face.size *= factor
    face.leading *= factor
    face.tracking *= factor
    return face
  }

  var font: CTFont {
    // The tags spell "wght", "wdth" and "opsz".
    let axes: [Int: CGFloat] = [
      0x7767_6874: weight, 0x7764_7468: width, 0x6f70_737a: min(max(size, 17), 96),
    ]
    // An open 4, and a colon in the middle of the digits.
    let features = [hasOpenFour ? "ss02" : nil, "ss03"].compactMap(\.self).map {
      [kCTFontOpenTypeFeatureTag: $0, kCTFontOpenTypeFeatureValue: 1] as [CFString: Any]
    }
    let descriptor = CTFontDescriptorCreateWithAttributes(
      [kCTFontVariationAttribute: axes, kCTFontFeatureSettingsAttribute: features]
        as CFDictionary)
    return CTFontCreateCopyWithAttributes(
      UIFont.systemFont(ofSize: size) as CTFont, size, nil, descriptor)
  }

  /// The outlines of a line that starts at zero, with y pointing up from its baseline.
  func path(_ text: String) -> CGPath {
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text,
        attributes: [
          NSAttributedString.Key(kCTFontAttributeName as String): font,
          .tracking: tracking,
        ]
      )
    )
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
      let count = CTRunGetGlyphCount(run)
      var glyphs = [CGGlyph](repeating: 0, count: count)
      var positions = [CGPoint](repeating: .zero, count: count)
      CTRunGetGlyphs(run, CFRange(), &glyphs)
      CTRunGetPositions(run, CFRange(), &positions)
      let attributes = CTRunGetAttributes(run) as! [CFString: Any]
      let font = attributes[kCTFontAttributeName] as! CTFont
      for (glyph, position) in zip(glyphs, positions) {
        guard let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
        path.addPath(
          outline, transform: CGAffineTransform(translationX: position.x, y: position.y))
      }
    }
    return path
  }
}
