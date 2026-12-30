import CoreGraphics
import CoreText
import UIKit

/// The sheet of a poster while it is drawn, measured in points from its top left corner.
///
/// Everything is drawn into one 8-bit Display P3 bitmap, so the colors of the light
/// reach the file as they were computed.
nonisolated struct PosterCanvas {

  /// A light gray that the cream of noon and the black of night both stand out from.
  static let paper = displayP3(0.872, 0.867, 0.846)
  static let ink = displayP3(0.085, 0.085, 0.09)

  private static func displayP3(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGColor {
    CGColor(
      colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!, components: [red, green, blue, 1])!
  }

  let moment: PosterMoment
  let format: PosterFormat
  let hasGrain: Bool

  private let scale: CGFloat
  private let context: CGContext

  /// - Parameter scale: The pixels of the picture for each point.
  init?(moment: PosterMoment, format: PosterFormat, hasGrain: Bool, scale: CGFloat) {
    guard
      let context = CGContext(
        data: nil,
        width: Int((format.size.width * scale).rounded()),
        height: Int((format.size.height * scale).rounded()),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.displayP3)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
      )
    else { return nil }
    self.moment = moment
    self.format = format
    self.hasGrain = hasGrain
    self.scale = scale
    self.context = context

    context.translateBy(x: 0, y: CGFloat(context.height))
    context.scaleBy(x: scale, y: -scale)
    fillSheet(with: Self.paper)
  }

  func makeImage() -> CGImage? {
    context.makeImage()
  }

  func fillSheet(with color: CGColor) {
    fill(CGPath(rect: CGRect(origin: .zero, size: format.size), transform: nil), with: color)
  }

  func fill(_ path: CGPath, with color: CGColor) {
    context.setFillColor(color)
    context.addPath(path)
    context.fillPath()
  }

  // MARK: - Light

  enum Outline {
    case rectangle
    case circle
    /// What another shape leaves of the circle.
    case crescent(coveredBy: CGPath)
    /// Any shape on the sheet, through which the light is seen.
    case shape(CGPath)
  }

  /// Draws the light at `date`, or at the moment of the poster.
  func drawLight(at date: Date? = nil, in rect: CGRect, outline: Outline = .rectangle) throws {
    try Task.checkCancellation()
    let date = date ?? moment.date
    let sky = moment.sky(at: date)
    let (cut, isRound): (CGPath, Bool) =
      switch outline {
      case .rectangle: (CGPath(rect: rect, transform: nil), false)
      case .circle: (CGPath(ellipseIn: rect, transform: nil), true)
      case .crescent(let cover):
        (CGPath(ellipseIn: rect, transform: nil).subtracting(cover), true)
      case .shape(let path): (path, false)
      }
    // Of 24 hours side by side, each shows a narrow part of a light as large as all of them.
    let toPixels = CGAffineTransform(scaleX: scale, y: scale)
    let part = cut.boundingBoxOfPath.intersection(rect)
      .offsetBy(dx: -rect.minX, dy: -rect.minY)
      .applying(toPixels).integral.applying(toPixels.inverted())

    let picture = SkyLightPicture.draw(
      form: moment.form,
      sky: sky,
      coordinate: moment.coordinate,
      pattern: moment.pattern,
      size: rect.size,
      scale: scale,
      part: part,
      motionTime: moment.motionTime,
      isCapsule: isRound,
      // The most the app asks of a display, whatever this one could show just now.
      exposure: LightExposure.exposure(
        availableHeadroom: LightExposure.requestedHeadroom,
        daylight: SkyPalette.daylight(sunAltitude: sky.sun.altitude)
      ),
      grain: hasGrain ? 0.1 : 0,
      grainSeed: UInt32(truncatingIfNeeded: Int(date.timeIntervalSinceReferenceDate))
    )
    guard let picture else { throw Poster.DrawingError() }

    context.saveGState()
    context.addPath(cut)
    context.clip()
    // Pictures stand on their head where y points down.
    context.translateBy(x: rect.minX + part.minX, y: rect.minY + part.maxY)
    context.scaleBy(x: 1, y: -1)
    context.draw(picture, in: CGRect(origin: .zero, size: part.size))
    context.restoreGState()
  }

  /// The width of the five swatches with the paper between them.
  static let swatchesWidth: CGFloat = 5 * 14 + 4 * 8

  /// Draws the five colors the light is mixed from, from the shadow to the source. They
  /// are as high as the capitals of small type.
  func drawSwatches(x: CGFloat, y: CGFloat) {
    let sky = moment.sky(at: moment.date)
    let composition = SkyComposition(sky: sky, coordinate: moment.coordinate, size: format.size)
    for (index, color) in composition.palette.stops.enumerated() {
      let square = CGRect(x: x + 22 * CGFloat(index), y: y, width: 14, height: 14)
      fill(CGPath(rect: square, transform: nil), with: Self.color(oklab: color))
    }
  }

  /// Covers the sheet with a paper lit by the source of the light. It is as light at
  /// every hour, and a pale source leaves it gray.
  func tintPaper() {
    let sky = moment.sky(at: moment.date)
    let composition = SkyComposition(sky: sky, coordinate: moment.coordinate, size: format.size)
    let source = composition.palette.stops[4]
    let chroma = max(hypot(source.y, source.z), 1e-6)
    let kept = min(chroma * 0.2, 0.03) / chroma
    fillSheet(with: Self.color(oklab: SIMD3(0.85, source.y * kept, source.z * kept)))
  }

  /// Reads the color as Display P3, as the scene does.
  private static func color(oklab color: SIMD3<Double>) -> CGColor {
    let l = pow(color.x + 0.3963377774 * color.y + 0.2158037573 * color.z, 3)
    let m = pow(color.x - 0.1055613458 * color.y - 0.0638541728 * color.z, 3)
    let s = pow(color.x - 0.0894841775 * color.y - 1.2914855480 * color.z, 3)
    return CGColor(
      colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!,
      components: [
        4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
        -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
        -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
        1,
      ]
    )!
  }

  // MARK: - Type

  /// The three sizes of type on the posters.
  struct TypeSize {

    let size: CGFloat
    let leading: CGFloat
    let tracking: CGFloat

    static let large = TypeSize(size: 88, leading: 96, tracking: -3)
    static let medium = TypeSize(size: 52, leading: 58, tracking: -1.2)
    static let small = TypeSize(size: 20, leading: 24, tracking: 0)

    fileprivate var font: UIFont {
      .systemFont(ofSize: size, weight: .medium)
    }
  }

  enum VerticalEdge {
    /// The top of the capitals and digits of the first line.
    case capitals
    /// The baseline of the last line.
    case baseline
  }

  enum HorizontalEdge {
    case left
    case center
    case right
  }

  /// Sets lines whose ink, rather than their boxes, stands at `x` and `y`.
  func drawText(
    _ lines: [String],
    _ type: TypeSize = .small,
    x: CGFloat,
    y: CGFloat,
    from edge: VerticalEdge = .capitals,
    aligned alignment: HorizontalEdge = .left
  ) {
    let firstBaseline =
      switch edge {
      case .capitals: y + type.font.capHeight
      case .baseline: y - type.leading * CGFloat(lines.count - 1)
      }

    context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    for (index, text) in lines.enumerated() {
      let line = Self.line(text, type)
      let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
      let bearing =
        switch alignment {
        case .left: ink.minX
        case .center: ink.midX
        case .right: ink.maxX
        }
      context.textPosition = CGPoint(
        x: x - bearing,
        y: firstBaseline + type.leading * CGFloat(index)
      )
      CTLineDraw(line, context)
    }
  }

  /// Breaks a sentence that is wider than `width` into two lines, as even as its words allow.
  func lines(_ text: String, _ type: TypeSize = .small, within width: CGFloat) -> [String] {
    func measure(_ text: String) -> CGFloat {
      CTLineGetTypographicBounds(Self.line(text, type), nil, nil, nil)
    }
    guard measure(text) > width else { return [text] }

    let words = text.split(separator: " ")
    let candidates = words.indices.dropFirst().map { index in
      [words[..<index], words[index...]].map { $0.joined(separator: " ") }
    }
    func widest(_ lines: [String]) -> CGFloat {
      lines.map(measure).max() ?? 0
    }
    return candidates.min { widest($0) < widest($1) } ?? [text]
  }

  private static func line(_ text: String, _ type: TypeSize) -> CTLine {
    CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text,
        attributes: [
          .font: type.font,
          .tracking: type.tracking,
          NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink,
        ]
      )
    )
  }

  enum DigitSpacing {
    /// As the font spaces them.
    case natural
    /// The same distance between the ink of all neighbors.
    case even(CGFloat)
  }

  /// Digits that fill `rect` from side to side and stand on its lower edge.
  ///
  /// Every time gets the same height and the same measure. The font's width axis
  /// makes up the difference, so 06:55 is set a little narrower than 17:10. A line of
  /// ones is still short at the font's widest, and is spread.
  func digits(
    _ text: String,
    in rect: CGRect,
    weight: CGFloat,
    spacing: DigitSpacing = .natural
  ) -> CGPath {
    let base = UIFont.systemFont(ofSize: 1_000) as CTFont

    func set(width: CGFloat, spread: CGFloat = 0) -> CGPath {
      // The tags spell "wght", "wdth" and "opsz".
      let axes: [Int: CGFloat] = [0x7767_6874: weight, 0x7764_7468: width, 0x6f70_737a: 96]
      let descriptor = CTFontDescriptorCreateWithAttributes(
        [kCTFontVariationAttribute: axes] as CFDictionary)
      let font = CTFontCreateCopyWithAttributes(base, 1_000, nil, descriptor)

      func glyph(_ character: Character) -> (path: CGPath, advance: CGFloat) {
        var unit = Array(String(character).utf16)
        var glyph = CGGlyph()
        var advance = CGSize.zero
        CTFontGetGlyphsForCharacters(font, &unit, &glyph, 1)
        CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
        return (CTFontCreatePathForGlyph(font, glyph, nil) ?? CGMutablePath(), advance.width)
      }

      // The top of a 1 is flat, so it tells the height of the digits.
      let height = glyph("1").path.boundingBoxOfPath.height
      let scale = rect.height / height
      let line = CGMutablePath()
      var x: CGFloat = 0
      for character in text {
        let (path, advance) = glyph(character)
        let ink = path.boundingBoxOfPath
        // The colon is drawn for lowercase; between digits it stands in the middle.
        let lift = character == ":" ? height / 2 - ink.midY : 0
        switch spacing {
        case .natural:
          line.addPath(path, transform: CGAffineTransform(translationX: x, y: lift))
          x += advance + spread / scale
        case .even(let gap):
          line.addPath(path, transform: CGAffineTransform(translationX: x - ink.minX, y: lift))
          x += ink.width + (gap + spread) / scale
        }
      }
      let ink = line.boundingBoxOfPath
      var place = CGAffineTransform(
        a: scale, b: 0, c: 0, d: -scale,
        tx: rect.minX - ink.minX * scale, ty: rect.maxY
      )
      return line.copy(using: &place)!
    }

    var narrow: CGFloat = 40
    var wide: CGFloat = 150
    for _ in 0..<12 {
      let middle = (narrow + wide) / 2
      if set(width: middle).boundingBoxOfPath.width > rect.width {
        wide = middle
      } else {
        narrow = middle
      }
    }
    let slack = rect.width - set(width: narrow).boundingBoxOfPath.width
    return set(width: narrow, spread: slack / CGFloat(text.count - 1))
  }
}
