import CoreGraphics
import Foundation

/// The layouts a poster can have.
nonisolated enum PosterStyle: String, CaseIterable, Identifiable {
  /// The light framed by paper, under the time.
  case plate
  /// The light running off the lower right corner, its left edge in line with the time.
  case corner
  /// The light from side to side between two rows of small type.
  case band
  /// A slot of light standing where the time falls between the two margins of the day.
  case hour
  /// A circle of light under a sentence about the sun or the moon.
  case disc
  /// Half a circle cut from the side of a paper that takes on the light's color.
  case half
  /// The time standing on the upper edge of the light.
  case horizon
  /// The light seen through the digits of the time.
  case window
  /// The time climbing along a tall slab of light.
  case spine
  /// All hours of the day as slits side by side, opened at the moment.
  case slit
  /// The lights of all hours of the day, with the moment in front.
  case day
  /// The hours in four rows of six, opened at the moment.
  case quarters

  static let storageKey = "posterStyle"

  var id: Self { self }

  var title: LocalizedStringResource {
    switch self {
    case .plate: "Plate"
    case .corner: "Corner"
    case .band: "Band"
    case .hour: "Hour"
    case .disc: "Disc"
    case .half: "Half"
    case .horizon: "Horizon"
    case .window: "Window"
    case .spine: "Spine"
    case .slit: "Slit"
    case .day: "Day"
    case .quarters: "Quarters"
    }
  }

  func draw(on canvas: PosterCanvas) throws {
    switch self {
    case .plate: try drawPlate(on: canvas)
    case .corner: try drawCorner(on: canvas)
    case .band: try drawBand(on: canvas)
    case .hour: try drawHour(on: canvas)
    case .disc: try drawDisc(on: canvas)
    case .half: try drawHalf(on: canvas)
    case .horizon: try drawHorizon(on: canvas)
    case .window: try drawWindow(on: canvas)
    case .spine: try drawSpine(on: canvas)
    case .slit: try drawSlit(on: canvas)
    case .day: try drawDay(on: canvas)
    case .quarters: try drawQuarters(on: canvas)
    }
  }
}

// MARK: - Prints

nonisolated extension PosterStyle {

  private func drawPlate(on canvas: PosterCanvas) throws {
    let moment = canvas.moment

    canvas.drawText([moment.time], .large, x: 56, y: 56)
    canvas.drawText([moment.dayAndYear, moment.summary], x: 644, y: 56, aligned: .right)
    try canvas.drawLight(in: CGRect(x: 56, y: 196, width: 588, height: 644))
    canvas.drawText(["Dusklit"], x: 56, y: 924, from: .baseline)
    canvas.drawText([moment.edition], x: 644, y: 924, from: .baseline, aligned: .right)
  }

  private func drawCorner(on canvas: PosterCanvas) throws {
    let moment = canvas.moment

    canvas.drawText(["Dusklit", moment.edition], x: 56, y: 56)
    canvas.drawText([moment.time], .large, x: 280, y: 56)
    try canvas.drawLight(in: CGRect(x: 280, y: 196, width: 420, height: 784))
    canvas.drawText(
      [moment.dayAndYear] + canvas.lines(moment.summary, within: 200),
      x: 56, y: 924, from: .baseline
    )
  }

  private func drawBand(on canvas: PosterCanvas) throws {
    let moment = canvas.moment

    canvas.drawText(["Dusklit"], x: 56, y: 56)
    canvas.drawText([moment.edition], x: 644, y: 56, aligned: .right)
    // The format of the sheet itself, lying down.
    try canvas.drawLight(in: CGRect(x: 0, y: 224, width: 700, height: 500))
    canvas.drawText([moment.time, moment.dayAndYear], x: 56, y: 924, from: .baseline)
    canvas.drawText([moment.summary], x: 644, y: 924, from: .baseline, aligned: .right)
  }
}

// MARK: - Openings

nonisolated extension PosterStyle {

  private func drawHour(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let slot = CGRect(
      x: (40 + 480 * moment.dayProgress).rounded(), y: 0, width: 140, height: 780)

    // The light is wider than the slot, so its waves stay long.
    try canvas.drawLight(
      in: slot.insetBy(dx: -70, dy: 0), outline: .shape(CGPath(rect: slot, transform: nil)))
    canvas.drawText([moment.time], .medium, x: slot.midX, y: 800, aligned: .center)
    canvas.drawText([moment.dayAndYear, moment.summary], x: 40, y: 940, from: .baseline)
    canvas.drawText(
      [moment.edition, "Dusklit"], x: 660, y: 940, from: .baseline, aligned: .right)
  }

  private func drawDisc(on canvas: PosterCanvas) throws {
    let moment = canvas.moment

    canvas.drawText(
      canvas.lines(moment.summary, .medium, within: 380), .medium, x: 40, y: 40)
    canvas.drawText([moment.time, moment.dayAndYear], x: 660, y: 40, aligned: .right)
    try canvas.drawLight(in: CGRect(x: 40, y: 320, width: 620, height: 620), outline: .circle)
    canvas.drawText(["Dusklit"], x: 40, y: 940, from: .baseline)
    canvas.drawText([moment.edition], x: 660, y: 940, from: .baseline, aligned: .right)
  }

  private func drawHalf(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let circle = CGRect(x: 250, y: 40, width: 900, height: 900)

    canvas.tintPaper()
    // The other half would lie beside the sheet.
    try canvas.drawLight(
      in: CGRect(x: 250, y: 40, width: 450, height: 900),
      outline: .shape(CGPath(ellipseIn: circle, transform: nil))
    )
    canvas.drawText([moment.dayNumber], .large, x: 40, y: 40)
    canvas.drawText([moment.dayAndYear], x: 40, y: 126)
    canvas.drawText(
      [moment.time, moment.summary, "Dusklit"], x: 40, y: 940, from: .baseline)
  }
}

// MARK: - Digits

nonisolated extension PosterStyle {

  private func drawHorizon(on canvas: PosterCanvas) throws {
    drawFacts(on: canvas, y: 40)
    canvas.fill(
      canvas.digits(
        canvas.moment.time, in: CGRect(x: 40, y: 210, width: 620, height: 150), weight: 800),
      with: PosterCanvas.ink
    )
    try canvas.drawLight(in: CGRect(x: 0, y: 360, width: 700, height: 620))
  }

  private func drawWindow(on canvas: PosterCanvas) throws {
    let digits = CGMutablePath()
    for (index, pair) in canvas.moment.time.split(separator: ":").enumerated() {
      digits.addPath(
        canvas.digits(
          String(pair),
          in: CGRect(x: 40, y: 40 + 400 * CGFloat(index), width: 620, height: 380),
          weight: 1_000,
          spacing: .even(20)
        )
      )
    }

    // Round digits reach a little beyond the flat ones.
    try canvas.drawLight(
      in: CGRect(x: 30, y: 30, width: 640, height: 800), outline: .shape(digits))
    drawFacts(on: canvas, y: 906)
  }

  /// One row of small type in the four columns of the sheet.
  private func drawFacts(on canvas: PosterCanvas, y: CGFloat) {
    let moment = canvas.moment

    canvas.drawText(["Dusklit", moment.edition], x: 40, y: y)
    canvas.drawText([moment.day, moment.year], x: 200, y: y)
    canvas.drawText(canvas.lines(moment.summary, within: 160), x: 360, y: y)
    canvas.drawSwatches(x: 660 - PosterCanvas.swatchesWidth, y: y)
  }

  private func drawSpine(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let digits = canvas.digits(
      moment.time, in: CGRect(x: 0, y: 0, width: 620, height: 146), weight: 500)
    // A quarter turn, so that the time reads upwards.
    var climb = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 40, ty: 660)

    canvas.fill(digits.copy(using: &climb)!, with: PosterCanvas.ink)
    canvas.drawText(["Dusklit", moment.edition], x: 40, y: 740)
    canvas.drawText([moment.day, moment.year], x: 40, y: 802)
    canvas.drawText(canvas.lines(moment.summary, within: 160), x: 40, y: 864)
    canvas.drawSwatches(x: 40, y: 926)
    try canvas.drawLight(in: CGRect(x: 226, y: 0, width: 474, height: 980))
  }
}

// MARK: - Hours

nonisolated extension PosterStyle {

  private func drawSlit(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let (dates, current) = moment.hours
    let field = CGRect(x: 56, y: 56, width: 588, height: 676)
    let columns = Folds(count: 24, open: current, folded: 12, length: field.width)

    for (hour, date) in dates.enumerated() {
      let column = columns[hour]
      let slit = CGRect(
        x: field.minX + column.lowerBound, y: field.minY,
        width: column.upperBound - column.lowerBound, height: field.height
      )
      try canvas.drawLight(
        at: date, in: field, outline: .shape(CGPath(rect: slit, transform: nil)))
    }

    // The type moves with the hour, and holds on to the side of it that is closer to
    // the edge of the sheet. The name takes the other side.
    let opening = columns[current]
    let isMorning = current < 12
    let x = field.minX + (isMorning ? opening.lowerBound : opening.upperBound)
    let side: PosterCanvas.HorizontalEdge = isMorning ? .left : .right
    canvas.drawText([moment.time], .large, x: x, y: 767, aligned: side)
    canvas.drawText(
      [moment.dayAndYear, moment.summary], x: x, y: 924, from: .baseline, aligned: side)
    canvas.drawText(
      ["Dusklit"], x: isMorning ? field.maxX : field.minX, y: 924, from: .baseline,
      aligned: isMorning ? .right : .left
    )
  }

  private func drawDay(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let (dates, current) = moment.hours
    func circle(_ hour: Int) -> CGRect {
      CGRect(x: 214, y: 56 + 19 * CGFloat(hour), width: 430, height: 430)
    }

    // Each hour lies on the one that is farther from the moment, and only what it leaves
    // of that one is drawn. A point of overlap keeps the paper out of the seam.
    func drawCrescent(of hour: Int, under neighbor: Int) throws {
      let covered = CGPath(ellipseIn: circle(neighbor).insetBy(dx: 1, dy: 1), transform: nil)
      try canvas.drawLight(
        at: dates[hour], in: circle(hour), outline: .crescent(coveredBy: covered))
    }
    for hour in 0..<current {
      try drawCrescent(of: hour, under: hour + 1)
    }
    for hour in (current + 1..<24).reversed() {
      try drawCrescent(of: hour, under: hour - 1)
    }
    // A ring of paper cuts the moment free.
    canvas.fill(
      CGPath(ellipseIn: circle(current).insetBy(dx: -3, dy: -3), transform: nil),
      with: PosterCanvas.paper
    )
    try canvas.drawLight(in: circle(current), outline: .circle)

    canvas.drawText([moment.dayAndYear], x: 56, y: 56)
    canvas.drawText([moment.time], .medium, x: 56, y: circle(current).midY - 18)
    canvas.drawText(["Dusklit"], x: 56, y: 924, from: .baseline)
  }

  private func drawQuarters(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let (dates, current) = moment.hours
    let field = CGRect(x: 56, y: 56, width: 588, height: 780)
    // Even widths, so that the edges fall on whole pixels in the half-size thumbnails too.
    let columns = Folds(count: 6, open: current % 6, folded: 44, length: field.width)
    let rows = Folds(count: 4, open: current / 6, folded: 60, length: field.height)

    for (hour, date) in dates.enumerated() {
      // Only the moment is cut free.
      let isMoment = hour == current
      let column = isMoment ? columns[hour % 6] : columns.uncut(hour % 6)
      let row = isMoment ? rows[hour / 6] : rows.uncut(hour / 6)
      let pane = CGRect(
        x: field.minX + column.lowerBound, y: field.minY + row.lowerBound,
        width: column.upperBound - column.lowerBound, height: row.upperBound - row.lowerBound
      )
      try canvas.drawLight(
        at: date, in: field, outline: .shape(CGPath(rect: pane, transform: nil)))
    }

    canvas.drawText([moment.time, moment.dayAndYear], x: 56, y: 924, from: .baseline)
    canvas.drawText(
      [moment.summary, "Dusklit"], x: 644, y: 924, from: .baseline, aligned: .right)
  }
}

/// A length divided into folds, of which one is open and takes what the others leave.
private nonisolated struct Folds {

  let count: Int
  let open: Int
  let folded: CGFloat
  let length: CGFloat

  /// The place of a fold. Four points of paper part the open one from its neighbors.
  subscript(index: Int) -> Range<CGFloat> {
    let place = uncut(index)
    guard index == open else { return place }
    return (index > 0 ? place.lowerBound + 4 : place.lowerBound)
      ..< (index < count - 1 ? place.upperBound - 4 : place.upperBound)
  }

  func uncut(_ index: Int) -> Range<CGFloat> {
    let opening = length - folded * CGFloat(count - 1)
    let start = folded * CGFloat(index) + (index > open ? opening - folded : 0)
    return start..<(start + (index == open ? opening : folded))
  }
}
