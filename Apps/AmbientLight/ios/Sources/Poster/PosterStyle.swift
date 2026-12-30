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

// MARK: - Type

nonisolated extension PosterStyle {

  /// The margins of all layouts.
  private static let margin: CGFloat = 40
  /// The distance between the light and the type above or below it.
  private static let gap: CGFloat = 28
  /// The second and the third of the four columns between the margins.
  private static let columns: (second: CGFloat, third: CGFloat) = (206, 372)

  /// The time across the measure, not taller than the light can bear.
  private func timeline(on canvas: PosterCanvas, width: CGFloat) -> PosterCanvas.Headline {
    let area = canvas.format.area(margin: Self.margin)
    return canvas.headline(
      [canvas.moment.time], in: CGSize(width: width, height: area.height * 0.38), tallest: 250)
  }

  /// The hour over the minutes.
  private func stack(
    on canvas: PosterCanvas, in box: CGSize, tallest: CGFloat
  ) -> PosterCanvas.Headline {
    let pairs = canvas.moment.time.split(separator: ":").map(String.init)
    return canvas.headline(pairs, in: box, tallest: tallest)
  }

  /// One row of small type in the columns of the sheet, on the baseline of its second line.
  private func drawFacts(on canvas: PosterCanvas, baseline y: CGFloat, hasSwatches: Bool = false) {
    let moment = canvas.moment
    let area = canvas.format.area(margin: Self.margin)

    canvas.drawText(["Dusklit", moment.edition], x: area.minX, y: y, from: .baseline)
    canvas.drawText([moment.day, moment.year], x: Self.columns.second, y: y, from: .baseline)
    canvas.drawText(
      canvas.lines(moment.summary, within: 168), x: Self.columns.third, y: y, from: .baseline)
    if hasSwatches {
      canvas.drawSwatches(
        x: area.maxX - PosterCanvas.swatchesWidth, y: y - canvas.factsHeight)
    }
  }
}

// MARK: - Prints

nonisolated extension PosterStyle {

  private func drawPlate(on canvas: PosterCanvas) throws {
    let area = canvas.format.area(margin: Self.margin)
    let time = timeline(on: canvas, width: area.width)

    canvas.draw(time, x: area.minX, y: area.minY)
    try canvas.drawLight(
      in: area.inset(
        top: time.size.height + Self.gap, bottom: canvas.factsHeight + Self.gap))
    drawFacts(on: canvas, baseline: area.maxY)
  }

  private func drawCorner(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let sheet = canvas.format.size
    let area = canvas.format.area(margin: Self.margin)
    let x = Self.columns.second
    let time = timeline(on: canvas, width: area.maxX - x)
    let top = area.minY + time.size.height + Self.gap

    canvas.draw(time, x: x, y: area.minY)
    try canvas.drawLight(
      in: CGRect(x: x, y: top, width: sheet.width - x, height: sheet.height - top))
    canvas.drawText(["Dusklit", moment.edition], x: area.minX, y: area.minY)
    drawFromFoot(
      [canvas.lines(moment.summary, within: 142), [moment.day, moment.year]],
      on: canvas, baseline: area.maxY)
  }

  /// Groups of small type at the left margin, from the lowest up.
  private func drawFromFoot(_ groups: [[String]], on canvas: PosterCanvas, baseline: CGFloat) {
    var y = baseline
    for lines in groups {
      canvas.drawText(lines, x: Self.margin, y: y, from: .baseline)
      y -= canvas.typeface.small.leading * CGFloat(lines.count) + 12
    }
  }

  private func drawBand(on canvas: PosterCanvas) throws {
    let area = canvas.format.area(margin: Self.margin)
    let time = timeline(on: canvas, width: area.width)

    drawFacts(on: canvas, baseline: area.minY + canvas.factsHeight)
    try canvas.drawLight(
      in: area.inset(
        top: canvas.factsHeight + Self.gap, bottom: time.size.height + Self.gap
      ).insetBy(dx: -area.minX, dy: 0))
    canvas.draw(time, x: area.minX, y: area.maxY, from: .baseline)
  }
}

// MARK: - Openings

nonisolated extension PosterStyle {

  private func drawHour(on canvas: PosterCanvas) throws {
    let area = canvas.format.area(margin: Self.margin)
    let width: CGFloat = 142
    let time = stack(on: canvas, in: CGSize(width: width, height: 360), tallest: 168)
    let slot = CGRect(
      x: (area.minX + (area.width - width) * canvas.moment.dayProgress).rounded(), y: 0,
      width: width,
      height: area.maxY - canvas.factsHeight - Self.gap - time.size.height - 18
    )

    // The light is wider than the slot, so its waves stay long.
    try canvas.drawLight(
      in: slot.insetBy(dx: -70, dy: 0), outline: .shape(CGPath(rect: slot, transform: nil)))
    canvas.draw(time, x: slot.minX, y: slot.maxY + 18)
    drawFacts(on: canvas, baseline: area.maxY)
  }

  private func drawDisc(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let area = canvas.format.area(margin: Self.margin)
    let circle = area.inset(top: area.height - area.width, bottom: 0)

    canvas.draw(
      canvas.headline(
        moment.summaryLines,
        in: CGSize(width: area.width, height: circle.minY - area.minY - 16),
        tallest: 92
      ),
      x: area.minX, y: area.minY
    )
    try canvas.drawLight(in: circle, outline: .circle)
    // One fact in each corner that the circle leaves.
    canvas.drawText([moment.time], x: area.minX, y: circle.minY + 12)
    canvas.drawText(
      [moment.day, moment.year], x: area.maxX, y: circle.minY + 12, aligned: .right)
    canvas.drawText(["Dusklit"], x: area.minX, y: area.maxY, from: .baseline)
    canvas.drawText(
      [moment.edition], x: area.maxX, y: area.maxY, from: .baseline, aligned: .right)
  }

  private func drawHalf(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let area = canvas.format.area(margin: Self.margin)
    let edge = canvas.format.size.width
    // The other half would lie beside the sheet.
    let circle = CGRect(
      x: edge - area.height / 2, y: area.minY, width: area.height, height: area.height)

    // The number grows until its lower right corner comes close to the circle, which
    // leaves less room the further down it reaches.
    let distance = circle.height / 2 + Self.gap
    func number(height: CGFloat) -> PosterCanvas.Headline {
      let rise = circle.height / 2 - height
      let room = edge - (distance * distance - rise * rise).squareRoot() - area.minX
      return canvas.headline(
        [moment.dayNumber], in: CGSize(width: room, height: height), tallest: height)
    }
    var fitting: CGFloat = 40
    var tooTall: CGFloat = 260
    while tooTall - fitting > 3 {
      let middle = (fitting + tooTall) / 2
      if number(height: middle).size.height > middle - 1 {
        fitting = middle
      } else {
        tooTall = middle
      }
    }
    let day = number(height: fitting)

    canvas.tintPaper()
    try canvas.drawLight(
      in: circle.divided(atDistance: circle.width / 2, from: .minXEdge).slice,
      outline: .shape(CGPath(ellipseIn: circle, transform: nil))
    )
    canvas.draw(day, x: area.minX, y: area.minY)
    canvas.drawText(
      [moment.day, moment.year], x: area.minX, y: area.minY + day.size.height + Self.gap)
    drawFromFoot(
      [["Dusklit"], [moment.time] + canvas.lines(moment.summary, within: 168)],
      on: canvas, baseline: area.maxY)
  }
}

// MARK: - Digits

nonisolated extension PosterStyle {

  private func drawHorizon(on canvas: PosterCanvas) throws {
    let sheet = canvas.format.size
    let area = canvas.format.area(margin: Self.margin)
    let time = timeline(on: canvas, width: area.width)
    let top = area.minY + canvas.factsHeight + Self.gap
    let horizon = top + time.size.height

    drawFacts(on: canvas, baseline: area.minY + canvas.factsHeight, hasSwatches: true)
    canvas.draw(time, x: area.minX, y: top)
    // Drawn last: round digits set a little below the horizon.
    try canvas.drawLight(
      in: CGRect(x: 0, y: horizon, width: sheet.width, height: sheet.height - horizon))
  }

  private func drawWindow(on canvas: PosterCanvas) throws {
    let area = canvas.format.area(margin: Self.margin)
    let window = area.inset(top: 0, bottom: canvas.factsHeight + 40)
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
          gap: gap
        )
      )
    }

    // Round digits reach a little beyond the flat ones.
    try canvas.drawLight(in: window.insetBy(dx: -10, dy: -10), outline: .shape(digits))
    drawFacts(on: canvas, baseline: area.maxY, hasSwatches: true)
  }

  private func drawSpine(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let sheet = canvas.format.size
    let area = canvas.format.area(margin: Self.margin)
    let small = canvas.typeface.small
    // Under the time stand the swatches and three facts of two lines each.
    let factsHeight = 26 + small.leading * 5 + small.capHeight + 24
    let length = area.height - factsHeight - Self.gap
    let time = canvas.headline(
      [moment.time], in: CGSize(width: length, height: 230), tallest: 230)
    // A quarter turn, so that the time reads upwards.
    var climb = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: area.minX, ty: area.minY + length)
    let digits = time.path(x: 0, y: 0).copy(using: &climb)!
    let edge = max(digits.boundingBoxOfPath.maxX + Self.gap, 226)

    canvas.fill(digits, with: PosterCanvas.ink)
    try canvas.drawLight(
      in: CGRect(x: edge, y: 0, width: sheet.width - edge, height: sheet.height))
    drawFromFoot(
      [
        canvas.lines(moment.summary, within: 168), [moment.day, moment.year],
        ["Dusklit", moment.edition],
      ],
      on: canvas, baseline: area.maxY - 26)
    canvas.drawSwatches(x: area.minX, y: area.maxY - 14)
  }
}

// MARK: - Hours

nonisolated extension PosterStyle {

  private func drawSlit(on canvas: PosterCanvas) throws {
    try drawHours(on: canvas, columns: 24, foldedWidth: 12, rows: 1, foldedHeight: 0)
  }

  private func drawQuarters(on canvas: PosterCanvas) throws {
    try drawHours(on: canvas, columns: 6, foldedWidth: 44, rows: 4, foldedHeight: 60)
  }

  /// All hours of the day folded around the moment, and the time as wide as its opening.
  private func drawHours(
    on canvas: PosterCanvas, columns: Int, foldedWidth: CGFloat, rows: Int, foldedHeight: CGFloat
  ) throws {
    let (dates, current) = canvas.moment.hours
    let area = canvas.format.area(margin: Self.margin)
    let columns = Folds(
      count: columns, open: current % columns, folded: foldedWidth, length: area.width)
    let opening = columns[columns.open]
    let time = canvas.headline(
      [canvas.moment.time],
      in: CGSize(width: opening.upperBound - opening.lowerBound, height: 180),
      tallest: 180
    )
    let field = area.inset(
      top: 0, bottom: canvas.factsHeight + time.size.height + 2 * Self.gap)
    let rows = Folds(
      count: rows, open: current / columns.count, folded: foldedHeight, length: field.height)

    for (hour, date) in dates.enumerated() {
      // Only the moment is cut free.
      let isMoment = hour == current
      let (row, column) = hour.quotientAndRemainder(dividingBy: columns.count)
      let x = isMoment ? columns[column] : columns.uncut(column)
      let y = isMoment ? rows[row] : rows.uncut(row)
      let pane = CGRect(
        x: field.minX + x.lowerBound, y: field.minY + y.lowerBound,
        width: x.upperBound - x.lowerBound, height: y.upperBound - y.lowerBound
      )
      try canvas.drawLight(
        at: date, in: field, outline: .shape(CGPath(rect: pane, transform: nil)))
    }

    canvas.draw(time, x: field.minX + opening.lowerBound, y: field.maxY + Self.gap)
    drawFacts(on: canvas, baseline: area.maxY)
  }

  private func drawDay(on canvas: PosterCanvas) throws {
    let moment = canvas.moment
    let (dates, current) = moment.hours
    let area = canvas.format.area(margin: Self.margin)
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

    let time = stack(
      on: canvas, in: CGSize(width: area.width - diameter - 24, height: 330), tallest: 150)
    // Beside the moment, but never into the small type above and below.
    let free = area.insetBy(dx: 0, dy: canvas.factsHeight + Self.gap)
    let y = min(
      max(circle(current).midY - time.size.height / 2, free.minY), free.maxY - time.size.height)
    canvas.draw(time, x: area.minX, y: y)
    canvas.drawText([moment.day, moment.year], x: area.minX, y: area.minY)
    canvas.drawText(["Dusklit", moment.edition], x: area.minX, y: area.maxY, from: .baseline)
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
