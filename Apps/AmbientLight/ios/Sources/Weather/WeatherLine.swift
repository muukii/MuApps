import SwiftUI

/// The next 24 hours of weather as one white line.
///
/// The line is the temperature, from now at the dot on the left. Rain and snow
/// hang from it at their hours, and open circles mark sunrise and sunset. Below it
/// stand only the times at which something happens.
struct WeatherLine: View {

  let day: WeatherDay
  /// Whether the line starts at the present, not at a time the person moved to.
  let startsNow: Bool

  @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize = 83
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      let layout = dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
        // A condition of two lines grows upward, away from the line.
        : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: 8))

      layout {
        Text(day.temperatures[0].formattedTemperature)
          .font(.system(size: temperatureSize, weight: .light))
          .lineLimit(1)
          .minimumScaleFactor(0.5)
          .layoutPriority(1)
        Text(day.condition)
          .font(.body)
          .lineLimit(2)
      }

      WeatherDrawing(day: day)

      EventLabels(day: day, startsNow: startsNow)
        .padding(.top, 12)
    }
    .foregroundStyle(.white)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Weather")
    .accessibilityValue(day.spokenSummary(startsNow: startsNow))
  }
}

/// The mark that Apple's terms ask for wherever its weather is shown.
struct WeatherCredit: View {

  var body: some View {
    Text(verbatim: "\u{F8FF} Weather")
      .weatherLabel(size: 11)
      .foregroundStyle(.white)
      .accessibilityLabel("Apple Weather")
  }
}

/// The small words, which step back behind the temperature and the line.
private struct WeatherLabelModifier: ViewModifier {

  @ScaledMetric private var size: CGFloat
  @Environment(\.colorSchemeContrast) private var contrast

  init(size: CGFloat) {
    _size = ScaledMetric(wrappedValue: size, relativeTo: .caption2)
  }

  func body(content: Content) -> some View {
    content
      .font(.system(size: size, weight: .medium))
      .lineLimit(1)
      .fixedSize()
      .opacity(opacity)
  }

  private var opacity: Double {
    switch contrast {
    case .increased: 1
    case .standard: 0.7
    @unknown default: 0.7
    }
  }
}

extension View {
  fileprivate func weatherLabel(size: CGFloat = 10) -> some View {
    modifier(WeatherLabelModifier(size: size))
  }
}

private struct WeatherDrawing: View {

  let day: WeatherDay

  private static let lineWidth: CGFloat = 2

  @ScaledMetric(relativeTo: .caption2) private var labelHeight = 14

  var body: some View {
    let top = labelHeight + 10

    GeometryReader { geometry in
      let curve = WeatherCurve(day: day, width: geometry.size.width, top: top)
      let labels = day.labeledHours

      Canvas { context, size in
        draw(curve, in: &context, size: size)
      }
      if let hour = labels.high {
        label(day.high, at: curve.point(at: Double(hour)), lift: -labelHeight)
      }
      if let hour = labels.low {
        label(day.low, at: curve.point(at: Double(hour)), lift: labelHeight + 1)
      }
    }
    // Below the line there is room for the longest rain.
    .frame(height: top + WeatherCurve.rise + 44)
  }

  private func label(_ temperature: Double, at point: CGPoint, lift: CGFloat) -> some View {
    Text(temperature.formattedTemperature)
      .weatherLabel()
      .position(x: point.x, y: point.y + lift)
  }

  private func draw(_ curve: WeatherCurve, in context: inout GraphicsContext, size: CGSize) {
    let stroke = StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round)
    func circle(at point: CGPoint, radius: CGFloat) -> Path {
      Path(
        ellipseIn: CGRect(
          x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius))
    }

    // Closer to the ends, a circle would touch the dot or stick out.
    let crossings = day.horizonCrossings
      .filter { (0.8...Double(WeatherDay.hourCount) - 0.8).contains($0) }
      .map(curve.point(at:))
    context.drawLayer { layer in
      var outside = Path(CGRect(origin: .zero, size: size).insetBy(dx: -8, dy: -8))
      for point in crossings { outside.addPath(circle(at: point, radius: 5)) }
      layer.clip(to: outside, style: FillStyle(eoFill: true))
      layer.stroke(curve.path, with: .foreground, style: stroke)
    }
    for point in crossings {
      context.stroke(circle(at: point, radius: 4), with: .foreground, lineWidth: Self.lineWidth)
    }
    context.fill(circle(at: curve.point(at: 0), radius: 4), with: .foreground)

    for (index, precipitation) in day.precipitation.enumerated() {
      guard let precipitation, precipitation.amount > 0 else { continue }
      let point = curve.point(at: day.precipitationHour(at: index))
      let start = point.y + 9

      switch precipitation.kind {
      case .rain:
        let path = Path {
          $0.move(to: CGPoint(x: point.x, y: start))
          $0.addLine(to: CGPoint(x: point.x, y: start + 30 * precipitation.strength))
        }
        context.stroke(path, with: .foreground, style: stroke)
      case .snow:
        // Every other hour hangs lower, so the flakes do not line up in rows.
        let shift: CGFloat = index.isMultiple(of: 2) ? 0 : 4
        for flake in 0..<max(1, Int((precipitation.strength * 4).rounded())) {
          let y = start + shift + CGFloat(flake) * 8
          context.fill(circle(at: CGPoint(x: point.x, y: y), radius: 1.6), with: .foreground)
        }
      }
    }
  }
}

/// The times under the line at which something happens: its start, the first rain or
/// snow, sunrise and sunset.
private struct EventLabels: View {

  let day: WeatherDay
  let startsNow: Bool

  @Environment(\.calendar) private var calendar
  @Environment(\.locale) private var locale

  var body: some View {
    HourLayout {
      Text(startsNow ? "Now" : name(of: day.start))
        .eventLabel(hour: 0)

      if let index = day.precipitation.firstIndex(where: { $0 != nil }), index > 0 {
        Text(name(of: day.precipitationDate(at: index)))
          .eventLabel(hour: day.precipitationHour(at: index))
      }

      ForEach(day.horizonCrossings, id: \.self) { hour in
        Text(name(of: day.start.addingTimeInterval(hour * 3_600)))
          .eventLabel(hour: hour)
      }
    }
  }

  /// Such as "3:42 PM" or "15:42".
  private func name(of date: Date) -> String {
    date.formatted(
      Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        .hour().minute())
  }
}

extension View {
  fileprivate func eventLabel(hour: Double) -> some View {
    weatherLabel()
      // `HourLayout` leaves a label out by giving it no width.
      .frame(minWidth: 0, maxWidth: .infinity)
      .clipped()
      .layoutValue(key: HourLayout.Hour.self, value: hour)
  }
}

/// Centers each view under its hour of the line, within the width. A view that would
/// touch an earlier one is left out.
private struct HourLayout: Layout {

  struct Hour: LayoutValueKey {
    static let defaultValue = 0.0
  }

  private let spacing: CGFloat = 8

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    return CGSize(
      width: proposal.replacingUnspecifiedDimensions().width,
      height: sizes.map(\.height).max() ?? 0
    )
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    var taken: [ClosedRange<CGFloat>] = []
    for subview in subviews {
      let width = subview.sizeThatFits(.unspecified).width
      let center = bounds.width * CGFloat(subview[Hour.self]) / CGFloat(WeatherDay.hourCount)
      let x: CGFloat = min(max(center - width / 2, 0), max(bounds.width - width, 0))
      let range = x...(x + width)
      let isFree = taken.allSatisfy {
        range.lowerBound >= $0.upperBound + spacing || range.upperBound <= $0.lowerBound - spacing
      }
      if isFree { taken.append(range) }
      subview.place(
        at: CGPoint(x: bounds.minX + x, y: bounds.minY),
        proposal: isFree ? .unspecified : ProposedViewSize(width: 0, height: nil)
      )
    }
  }
}

// MARK: - Formatting

extension Double {

  /// Degrees Celsius in the unit the person uses for weather.
  fileprivate var formattedTemperature: String {
    Measurement(value: self, unit: UnitTemperature.celsius)
      .formatted(
        .measurement(
          width: .narrow,
          usage: .weather,
          hidesScaleName: true,
          numberFormatStyle: .number.precision(.fractionLength(0))
        )
      )
      // A hyphen is too short to be seen before a large light digit.
      .replacing("-", with: "\u{2212}")
  }
}

extension WeatherDay {

  fileprivate func spokenSummary(startsNow: Bool) -> String {
    let time = Date.FormatStyle.dateTime.hour().minute()
    let state = "\(temperatures[0].formattedTemperature), \(condition)"
    let range = "Between \(low.formattedTemperature) and \(high.formattedTemperature)"
    var parts = [
      startsNow ? state : "At \(start.formatted(time)): \(state)",
      "\(range) in the \(startsNow ? "next 24 hours" : "24 hours from then")",
    ]
    if let first = precipitation.firstIndex(where: { $0 != nil }), let falling = precipitation[first] {
      let name =
        switch falling.kind {
        case .rain: "Rain"
        case .snow: "Snow"
        }
      parts.append(
        first == 0
          ? "\(name) \(startsNow ? "now" : "at that time")"
          : "\(name) from \(precipitationDate(at: first).formatted(time))")
    }
    return parts.joined(separator: ". ")
  }
}

#if DEBUG
#Preview("Every Weather") {
  ScrollView {
    VStack(spacing: 40) {
      ForEach(SampleWeather.allCases, id: \.self) { sample in
        if let day = WeatherDay(
          forecast: sample.forecast(from: .now),
          start: .now,
          coordinate: GeographicCoordinate(latitude: 35.7, longitude: 139.8)
        ) {
          WeatherLine(day: day, startsNow: true)
        }
      }
    }
    .padding(28)
  }
  .background(.indigo)
}
#endif
