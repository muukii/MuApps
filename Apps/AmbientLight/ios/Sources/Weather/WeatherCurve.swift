import SwiftUI

/// Where the line of a day's temperatures runs in a drawing of `width`.
nonisolated struct WeatherCurve {

  /// The height between the warmest and the coldest point.
  static let rise: CGFloat = 54
  /// What the line keeps free to the sides, for the dot at its start.
  private static let inset: CGFloat = 4
  /// A day that hardly changes must look like one, so the scale never spans
  /// fewer degrees Celsius than this.
  private static let smallestSpan = 8.0

  /// What the line follows: the day's temperatures without their small ups and downs.
  private let temperatures: [Double]
  private let width: CGFloat
  /// The middle between the warmest and the coldest point.
  private let center: CGFloat
  private let middle: Double
  private let span: Double

  init(day: WeatherDay, width: CGFloat, top: CGFloat) {
    temperatures = day.smoothedTemperatures
    self.width = width
    center = top + Self.rise / 2
    let (low, high) = (temperatures.min()!, temperatures.max()!)
    middle = (high + low) / 2
    span = max(high - low, Self.smallestSpan)
  }

  /// The point of the line `hour` hours after its start.
  func point(at hour: Double) -> CGPoint {
    let index = min(max(Int(hour), 0), temperatures.count - 2)
    let t = hour - Double(index)
    let (y0, y1) = (temperatures[index], temperatures[index + 1])
    let (m0, m1) = (slope(at: index), slope(at: index + 1))
    let temperature =
      (1 + 2 * t) * (1 - t) * (1 - t) * y0 + t * (1 - t) * (1 - t) * m0
      + t * t * (3 - 2 * t) * y1 + t * t * (t - 1) * m1
    return CGPoint(x: x(at: hour), y: y(temperature))
  }

  /// One smooth curve through the smoothed temperature of every hour.
  var path: Path {
    Path { path in
      path.move(to: point(at: 0))
      for index in temperatures.indices.dropLast() {
        let next = index + 1
        path.addCurve(
          to: point(at: Double(next)),
          control1: CGPoint(
            x: x(at: Double(index) + 1 / 3), y: y(temperatures[index] + slope(at: index) / 3)),
          control2: CGPoint(
            x: x(at: Double(next) - 1 / 3), y: y(temperatures[next] - slope(at: next) / 3))
        )
      }
    }
  }

  private func slope(at index: Int) -> Double {
    let before = max(index - 1, 0)
    let after = min(index + 1, temperatures.count - 1)
    return (temperatures[after] - temperatures[before]) / Double(after - before)
  }

  private func x(at hour: Double) -> CGFloat {
    Self.inset + (width - 2 * Self.inset) * hour / CGFloat(temperatures.count - 1)
  }

  private func y(_ temperature: Double) -> CGFloat {
    center - Self.rise * (temperature - middle) / span
  }
}

nonisolated extension WeatherDay {

  /// The temperatures as a line shows them: how the day warms and cools, without the
  /// tenths of a degree by which a forecast strays from hour to hour.
  ///
  /// Each is an average of the hours around it, which count less the farther away
  /// they are. The first and the last stay as they are.
  var smoothedTemperatures: [Double] {
    // In hours. More would also level the short cold before sunrise.
    let deviation = 1.5
    let reach = Int((3 * deviation).rounded(.up))
    let last = temperatures.count - 1

    // Past the ends the line goes on in the direction that it came from.
    func temperature(at hour: Int) -> Double {
      if hour < 0 { return 2 * temperatures[0] - temperatures[-hour] }
      if hour > last { return 2 * temperatures[last] - temperatures[2 * last - hour] }
      return temperatures[hour]
    }
    let weights = (-reach...reach).map { exp(-pow(Double($0) / deviation, 2) / 2) }
    let total = weights.reduce(0, +)
    return temperatures.indices.map { hour in
      zip(-reach...reach, weights).reduce(0) { $0 + temperature(at: hour + $1.0) * $1.1 } / total
    }
  }

  /// The hours at which the line is labeled with the day's highest and lowest value:
  /// where it is highest and lowest itself.
  ///
  /// A label is left out where it would meet the large temperature's own dot or
  /// the end of the line, where rain or snow hangs in its place, and when both
  /// would read the same.
  var labeledHours: (high: Int?, low: Int?) {
    guard high.rounded() != low.rounded() else { return (nil, nil) }
    func hasRoom(_ hour: Int) -> Bool { (3...Self.hourCount - 2).contains(hour) }
    let line = smoothedTemperatures
    let warmest = line.firstIndex(of: line.max()!)!
    let coldest = line.firstIndex(of: line.min()!)!
    let isDry = hasRoom(coldest) && precipitation[coldest - 2...coldest + 2].allSatisfy { $0 == nil }
    return (hasRoom(warmest) ? warmest : nil, isDry ? coldest : nil)
  }
}

nonisolated extension WeatherForecast.Precipitation {

  /// How strong it looks, from 0 to 1. The eye tells a drizzle from a shower more
  /// easily than two downpours, so small amounts take up more of the range.
  var strength: Double {
    (min(amount, 6) / 6).squareRoot()
  }
}
