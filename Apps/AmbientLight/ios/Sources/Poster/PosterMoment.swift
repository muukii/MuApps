import Foundation

/// The moment of the light that a poster keeps, with everything the light is made from.
nonisolated struct PosterMoment: Equatable, Sendable {

  /// The time the light showed.
  let date: Date
  let timeZone: TimeZone
  let coordinate: GeographicCoordinate
  let form: SkyLightForm
  /// The pattern on the screen, which stays that of today when the ruler shows another day.
  let pattern: SkyPattern
  /// The seconds the light had moved.
  let motionTime: TimeInterval

  /// The share of the day that has passed, from 0 to 1.
  var dayProgress: Double {
    let day = calendar.dateInterval(of: .day, for: date)!
    return date.timeIntervalSince(day.start) / day.duration
  }

  /// The day in 24 equal hours, of which the one that holds the moment is the moment
  /// itself. A day that changes its clocks has longer or shorter ones.
  var hours: (dates: [Date], current: Int) {
    let day = calendar.dateInterval(of: .day, for: date)!
    let hour = day.duration / 24
    let current = min(Int(dayProgress * 24), 23)
    let dates = (0..<24).map { index in
      index == current ? date : day.start.addingTimeInterval(Double(index) * hour)
    }
    return (dates, current)
  }

  func sky(at date: Date) -> SkyEphemeris {
    SkyEphemeris(date: date, coordinate: coordinate)
  }

  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    return calendar
  }
}

// MARK: - Words

// None of them tells the place.
nonisolated extension PosterMoment {

  /// Always four digits: the layouts are drawn around them.
  var time: String {
    date.formatted(
      style
        .hour(.twoDigits(amPM: .omitted))
        .minute(.twoDigits)
    )
  }

  var day: String {
    date.formatted(style.day().month(.wide))
  }

  var year: String {
    date.formatted(style.year())
  }

  var dayAndYear: String {
    "\(day) \(year)"
  }

  /// The number of the day in its year.
  var dayNumber: String {
    String(calendar.ordinality(of: .day, in: .year, for: date)!)
  }

  /// The number of the day, like that of a print in an edition.
  var edition: String {
    "No. \(dayNumber)"
  }

  /// Where the sun or the moon stands.
  var summary: String {
    let sky = sky(at: date)
    return String(localized: SkyMoment(sky: sky).summary(sky: sky, locale: Self.locale))
  }

  /// The same in two lines, broken where the sentence takes a breath: before it says where
  /// the sun stands, or what the moon does.
  var summaryLines: [String] {
    let summary = summary
    for word in [" below ", " above ", " is "] {
      if let range = summary.range(of: word) {
        return [
          String(summary[..<range.lowerBound]),
          String(summary[summary.index(after: range.lowerBound)...]),
        ]
      }
    }
    return [summary]
  }

  /// The app speaks English, and the numbers on a poster keep to it in every region.
  private static let locale = Locale(identifier: "en_GB")

  private var style: Date.FormatStyle {
    Date.FormatStyle(
      locale: Self.locale,
      calendar: calendar,
      timeZone: timeZone
    )
  }
}
