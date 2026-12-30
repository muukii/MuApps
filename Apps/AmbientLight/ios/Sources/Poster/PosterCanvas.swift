import CoreGraphics
import Foundation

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
  let typeface: PosterTypeface
  let hasGrain: Bool

  private let scale: CGFloat
  private let context: CGContext

  /// - Parameter scale: The pixels of the picture for each point.
  init?(
    moment: PosterMoment,
    format: PosterFormat,
    typeface: PosterTypeface,
    hasGrain: Bool,
    scale: CGFloat
  ) {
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
    self.typeface = typeface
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

  enum VerticalEdge {
    /// The top of the capitals and digits of the first line.
    case capitals
    /// The baseline of the last line.
    case baseline
  }

  enum HorizontalEdge {
    case left
    case right
  }

  /// The height of two lines of small type, from the capitals of the first to the baseline
  /// of the second.
  var factsHeight: CGFloat {
    typeface.small.leading + typeface.small.capHeight
  }

  /// Sets lines of small type whose ink, rather than their boxes, stands at `x` and `y`.
  func drawText(
    _ lines: [String],
    x: CGFloat,
    y: CGFloat,
    from edge: VerticalEdge = .capitals,
    aligned alignment: HorizontalEdge = .left
  ) {
    let path = Self.path(lines, typeface.small, x: x, y: y, from: edge, aligned: alignment)
    fill(path, with: Self.ink)
  }

  /// Breaks a sentence of small type into as few lines as fit `width`, as even as its words
  /// allow.
  func lines(_ text: String, within width: CGFloat) -> [String] {
    let words = text.split(separator: " ")
    // Each bit is a gap between two words, and tells whether the line breaks there.
    let candidates = (0..<(1 << (words.count - 1))).map { breaks in
      words.indices.dropFirst().reduce(into: [String(words[0])]) { lines, index in
        if breaks >> (index - 1) & 1 == 1 {
          lines.append(String(words[index]))
        } else {
          lines[lines.count - 1] += " " + words[index]
        }
      }
    }
    let measured = candidates.map { lines in
      let widest = lines.map { typeface.small.path($0).boundingBoxOfPath.width }.max() ?? 0
      return (lines: lines, width: widest)
    }
    let fitting = measured.filter { $0.width <= width }
      .min { ($0.lines.count, $0.width) < ($1.lines.count, $1.width) }
    return (fitting ?? measured.min { $0.width < $1.width })?.lines ?? [text]
  }

  /// Large type that has taken its size from the layout.
  struct Headline {

    let lines: [String]
    let face: PosterFace
    /// The size of its ink, where round digits reach a little beyond the flat ones.
    let size: CGSize

    func path(x: CGFloat, y: CGFloat, from edge: VerticalEdge = .capitals) -> CGPath {
      PosterCanvas.path(lines, face, x: x, y: y, from: edge, aligned: .left)
    }
  }

  func draw(_ headline: Headline, x: CGFloat, y: CGFloat, from edge: VerticalEdge = .capitals) {
    fill(headline.path(x: x, y: y, from: edge), with: Self.ink)
  }

  /// The largest type in which `lines` fit the box, with digits no taller than `tallest`.
  ///
  /// The spacing is never opened to fill the measure. The font's width axis does that as
  /// far as the typeface goes, and what is still too narrow stays short: 11:11 reads as
  /// one time, not as four strokes.
  func headline(_ lines: [String], in box: CGSize, tallest: CGFloat) -> Headline {
    let isSentence = lines.contains { $0.contains(where: \.isLetter) }

    func extent(_ lines: [String], _ face: PosterFace) -> CGSize {
      CGSize(
        width: lines.map { face.path($0).boundingBoxOfPath.width }.max() ?? 0,
        height: face.capHeight + face.leading * CGFloat(lines.count - 1)
      )
    }

    let tallest =
      if isSentence {
        tallest
      } else {
        // Ones may grow a little beyond zeros, not to twice their size.
        min(
          tallest,
          1.25 * typeface.display.capHeight * box.width
            / extent(lines.map { $0.replacing(/\d/, with: "0") }, typeface.display).width
        )
      }

    func fitted(width: CGFloat) -> PosterFace {
      var face = typeface.display
      face.width = width
      if !isSentence {
        // Digits have nothing below the baseline, and stand closer than words.
        face.leading = face.capHeight + 14
      }
      // The letters change a little with their size, so one step does not get there.
      for _ in 0..<4 {
        let size = extent(lines, face)
        face = face.scaled(
          by: min(box.width / size.width, box.height / size.height, tallest / face.capHeight))
      }
      return face
    }
    func headline(_ face: PosterFace) -> Headline {
      Headline(lines: lines, face: face, size: extent(lines, face))
    }

    let own = headline(fitted(width: typeface.display.width))
    if !isSentence, own.size.width > box.width - 0.5 {
      return own
    }
    // As tall as the narrowest letters get, and then as wide as they can be at that height.
    var face = fitted(width: typeface.displayWidths.lowerBound)
    var tooWide = typeface.displayWidths.upperBound
    let height = face.capHeight
    while tooWide - face.width > 2 {
      let wider = fitted(width: (face.width + tooWide) / 2)
      if wider.capHeight > height - 0.5 {
        face = wider
      } else {
        tooWide = wider.width
      }
    }
    return headline(face)
  }

  private static func path(
    _ lines: [String],
    _ face: PosterFace,
    x: CGFloat,
    y: CGFloat,
    from edge: VerticalEdge,
    aligned alignment: HorizontalEdge
  ) -> CGPath {
    let firstBaseline =
      switch edge {
      case .capitals: y + face.capHeight
      case .baseline: y - face.leading * CGFloat(lines.count - 1)
      }
    let path = CGMutablePath()
    for (index, text) in lines.enumerated() {
      let line = face.path(text)
      let ink = line.boundingBoxOfPath
      let bearing =
        switch alignment {
        case .left: ink.minX
        case .right: ink.maxX
        }
      path.addPath(
        line,
        transform: CGAffineTransform(
          a: 1, b: 0, c: 0, d: -1,
          tx: x - bearing, ty: firstBaseline + face.leading * CGFloat(index)
        )
      )
    }
    return path
  }

  /// Two digits that fill `rect` from side to side, `gap` apart.
  ///
  /// Every pair gets the same height and the same measure. The font's width axis makes up
  /// the difference. A pair of ones is still short at the font's widest, and moves apart:
  /// here the digits are the frame of the light and have to reach its corners.
  func digits(_ text: String, in rect: CGRect, gap: CGFloat) -> CGPath {

    func set(width: CGFloat, spread: CGFloat = 0) -> CGPath {
      let face = PosterFace(
        size: 1_000, leading: 0, weight: typeface.windowWeight, width: width, tracking: 0)
      let scale = rect.height / face.capHeight
      let line = CGMutablePath()
      var x: CGFloat = 0
      for character in text {
        let digit = face.path(String(character))
        let ink = digit.boundingBoxOfPath
        line.addPath(digit, transform: CGAffineTransform(translationX: x - ink.minX, y: 0))
        x += ink.width + (gap + spread) / scale
      }
      var place = CGAffineTransform(
        a: scale, b: 0, c: 0, d: -scale, tx: rect.minX, ty: rect.maxY)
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
