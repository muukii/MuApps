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

  private static let storageKey = "posterStyle"

  /// The one chosen last.
  static var saved: PosterStyle {
    UserDefaults.standard.string(forKey: storageKey).flatMap(PosterStyle.init) ?? .plate
  }

  func save() {
    UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
  }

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
    let area = canvas.format.area(margin: 56)

    canvas.drawText([moment.time], .large, x: area.minX, y: area.minY)
    canvas.drawText(
      [moment.dayAndYear, moment.summary], x: area.maxX, y: area.minY, aligned: .right)
    try canvas.drawLight(in: area.inset(top: 140, bottom: 84))
    canvas.drawText(["Dusklit"], x: area.minX, y: area.maxY, from: .baseline)
    canvas.drawText(
      [moment.edition], x: area.maxX, y: area.maxY, from: .baseline, aligned: .right)
  }

  private func drawCorner(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let sheet = canvas.format.size
    let area = canvas.format.area(margin: 56)
    let x: CGFloat = 288
    let top = area.minY + 140

    canvas.drawText(["Dusklit", moment.edition], x: area.minX, y: area.minY)
    canvas.drawText([moment.time], .large, x: x, y: area.minY)
    try canvas.drawLight(
      in: CGRect(x: x, y: top, width: sheet.width - x, height: sheet.height - top))
    canvas.drawText(
      [moment.dayAndYear] + canvas.lines(moment.summary, within: 200),
      x: area.minX, y: area.maxY, from: .baseline
    )
  }

  private func drawBand(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let area = canvas.format.area(margin: 56)

    canvas.drawText(["Dusklit"], x: area.minX, y: area.minY)
    canvas.drawText([moment.edition], x: area.maxX, y: area.minY, aligned: .right)
    try canvas.drawLight(
      in: area.inset(top: 130, bottom: 154).insetBy(dx: -area.minX, dy: 0))
    canvas.drawText(
      [moment.time, moment.dayAndYear], x: area.minX, y: area.maxY, from: .baseline)
    canvas.drawText(
      [moment.summary], x: area.maxX, y: area.maxY, from: .baseline, aligned: .right)
  }
}

// MARK: - Openings

nonisolated extension PosterStyle {

  private func drawHour(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let area = canvas.format.area(margin: 40)
    let width: CGFloat = 140
    let slot = CGRect(
      x: (area.minX + (area.width - width) * moment.dayProgress).rounded(), y: 0,
      width: width, height: area.maxY - 160
    )

    // The light is wider than the slot, so its waves stay long.
    try canvas.drawLight(
      in: slot.insetBy(dx: -70, dy: 0), outline: .shape(CGPath(rect: slot, transform: nil)))
    canvas.drawText([moment.time], .medium, x: slot.midX, y: slot.maxY + 20, aligned: .center)
    canvas.drawText(
      [moment.dayAndYear, moment.summary], x: area.minX, y: area.maxY, from: .baseline)
    canvas.drawText(
      [moment.edition, "Dusklit"], x: area.maxX, y: area.maxY, from: .baseline, aligned: .right)
  }

  private func drawDisc(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let area = canvas.format.area(margin: 40)

    canvas.drawText(
      canvas.lines(moment.summary, .medium, within: 380), .medium, x: area.minX, y: area.minY)
    canvas.drawText(
      [moment.time, moment.dayAndYear], x: area.maxX, y: area.minY, aligned: .right)
    try canvas.drawLight(
      in: area.inset(top: area.height - area.width, bottom: 0), outline: .circle)
    canvas.drawText(["Dusklit"], x: area.minX, y: area.maxY, from: .baseline)
    canvas.drawText(
      [moment.edition], x: area.maxX, y: area.maxY, from: .baseline, aligned: .right)
  }

  private func drawHalf(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let area = canvas.format.area(margin: 40)
    let edge = canvas.format.size.width
    // The other half would lie beside the sheet.
    let circle = CGRect(
      x: edge - area.height / 2, y: area.minY, width: area.height, height: area.height)

    canvas.tintPaper()
    try canvas.drawLight(
      in: circle.divided(atDistance: circle.width / 2, from: .minXEdge).slice,
      outline: .shape(CGPath(ellipseIn: circle, transform: nil))
    )
    canvas.drawText([moment.dayNumber], .large, x: area.minX, y: area.minY)
    canvas.drawText([moment.dayAndYear], x: area.minX, y: area.minY + 86)
    canvas.drawText(
      [moment.time, moment.summary, "Dusklit"], x: area.minX, y: area.maxY, from: .baseline)
  }
}

// MARK: - Digits

nonisolated extension PosterStyle {

  private func drawHorizon(on canvas: PosterCanvas) throws {
    let sheet = canvas.format.size
    let area = canvas.format.area(margin: 40)
    let horizon = area.minY + 310

    drawFacts(on: canvas, y: area.minY)
    canvas.fill(
      canvas.digits(
        canvas.moment.time,
        in: CGRect(x: area.minX, y: horizon - 150, width: area.width, height: 150),
        weight: 800
      ),
      with: PosterCanvas.ink
    )
    try canvas.drawLight(
      in: CGRect(x: 0, y: horizon, width: sheet.width, height: sheet.height - horizon))
  }

  private func drawWindow(on canvas: PosterCanvas) throws {
    let area = canvas.format.area(margin: 40)
    let facts = area.maxY - Self.factsHeight
    let window = area.inset(top: 0, bottom: area.maxY - facts + 40)
    let gap: CGFloat = 20
    let height = (window.height - gap) / 2
    let digits = CGMutablePath()
    for (index, pair) in canvas.moment.time.split(separator: ":").enumerated() {
      digits.addPath(
        canvas.digits(
          String(pair),
          in: CGRect(
            x: window.minX, y: window.minY + (height + gap) * CGFloat(index),
            width: window.width, height: height
          ),
          weight: 1_000,
          spacing: .even(gap)
        )
      )
    }

    // Round digits reach a little beyond the flat ones.
    try canvas.drawLight(in: window.insetBy(dx: -10, dy: -10), outline: .shape(digits))
    drawFacts(on: canvas, y: facts)
  }

  /// From the capitals of the first line to the baseline of the second.
  private static let factsHeight: CGFloat = 38

  /// One row of small type in the four columns of the sheet.
  private func drawFacts(on canvas: PosterCanvas, y: CGFloat) {
    let moment = canvas.moment

    let area = canvas.format.area(margin: 40)

    canvas.drawText(["Dusklit", moment.edition], x: area.minX, y: y)
    canvas.drawText([moment.day, moment.year], x: 206, y: y)
    canvas.drawText(canvas.lines(moment.summary, within: 160), x: 372, y: y)
    canvas.drawSwatches(x: area.maxX - PosterCanvas.swatchesWidth, y: y)
  }

  private func drawSpine(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let sheet = canvas.format.size
    let area = canvas.format.area(margin: 40)
    let facts = area.maxY - 200
    let length = facts - 80 - area.minY
    let digits = canvas.digits(
      moment.time, in: CGRect(x: 0, y: 0, width: length, height: 146), weight: 500)
    // A quarter turn, so that the time reads upwards.
    var climb = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: area.minX, ty: area.minY + length)

    canvas.fill(digits.copy(using: &climb)!, with: PosterCanvas.ink)
    canvas.drawText(["Dusklit", moment.edition], x: area.minX, y: facts)
    canvas.drawText([moment.day, moment.year], x: area.minX, y: facts + 62)
    canvas.drawText(canvas.lines(moment.summary, within: 160), x: area.minX, y: facts + 124)
    canvas.drawSwatches(x: area.minX, y: facts + 186)
    try canvas.drawLight(
      in: CGRect(x: 226, y: 0, width: sheet.width - 226, height: sheet.height))
  }
}

// MARK: - Hours

nonisolated extension PosterStyle {

  private func drawSlit(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let (dates, current) = moment.hours
    let area = canvas.format.area(margin: 56)
    let field = area.inset(top: 0, bottom: 192)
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
    canvas.drawText([moment.time], .large, x: x, y: field.maxY + 35, aligned: side)
    canvas.drawText(
      [moment.dayAndYear, moment.summary], x: x, y: area.maxY, from: .baseline, aligned: side)
    canvas.drawText(
      ["Dusklit"], x: isMorning ? area.maxX : area.minX, y: area.maxY, from: .baseline,
      aligned: isMorning ? .right : .left
    )
  }

  private func drawDay(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let (dates, current) = moment.hours
    let area = canvas.format.area(margin: 56)
    let diameter: CGFloat = 430
    // From the top of the sheet to the bottom.
    let step = (area.height - diameter) / 23
    func circle(_ hour: Int) -> CGRect {
      CGRect(
        x: area.maxX - diameter, y: area.minY + step * CGFloat(hour),
        width: diameter, height: diameter
      )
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

    canvas.drawText([moment.dayAndYear], x: area.minX, y: area.minY)
    canvas.drawText([moment.time], .medium, x: area.minX, y: circle(current).midY - 18)
    canvas.drawText(["Dusklit"], x: area.minX, y: area.maxY, from: .baseline)
  }

  private func drawQuarters(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let (dates, current) = moment.hours
    let area = canvas.format.area(margin: 56)
    let field = area.inset(top: 0, bottom: 88)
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

    canvas.drawText(
      [moment.time, moment.dayAndYear], x: area.minX, y: area.maxY, from: .baseline)
    canvas.drawText(
      [moment.summary, "Dusklit"], x: area.maxX, y: area.maxY, from: .baseline, aligned: .right)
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

nonisolated extension CGRect {

  fileprivate func inset(top: CGFloat, bottom: CGFloat) -> CGRect {
    CGRect(x: minX, y: minY + top, width: width, height: height - top - bottom)
  }
}
