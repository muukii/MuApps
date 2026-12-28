import Foundation

/// The last 24 hours of the sky, played in seconds and ending at the present.
///
/// At a constant speed, sunrise and sunset would be over in a blink. So time
/// runs slower while the sun is near the horizon, and slows down as it reaches
/// the present, where it goes on at its real speed.
nonisolated struct DayPassage: Equatable, Sendable {

  static let duration: TimeInterval = 14
  private static let span: TimeInterval = 24 * 3_600
  private static let stepCount = 288

  private let start: Date
  /// The moment the sky shows when the passage ends.
  private let arrival: Date
  /// The share of the playing time used up at each evenly spaced moment of the day.
  private let playedShares: [Double]

  /// - Parameters:
  ///   - start: When the passage begins to play.
  ///   - arrival: The moment of the sky to end at.
  init(coordinate: GeographicCoordinate, start: Date, arrival: Date) {
    self.start = start
    self.arrival = arrival

    var total = 0.0
    var playedTimes = [0.0]
    for step in 0..<Self.stepCount {
      let position = Double(step) / Double(Self.stepCount)
      let date = arrival.addingTimeInterval(Self.span * (position - 1))
      let sunAltitude = SkyEphemeris(date: date, coordinate: coordinate).sun.altitude
      total += 1 + 5 * exp(-pow(sunAltitude / 9, 2))
      playedTimes.append(total)
    }
    playedShares = playedTimes.map { $0 / total }
  }

  /// The moment of the sky to show at `date`, or nothing once the day has passed.
  func playingDate(at date: Date) -> Date? {
    date.timeIntervalSince(start) < Self.duration ? skyDate(at: date) : nil
  }

  /// The moment of the sky at `date`, which goes on past the end of the day.
  func skyDate(at date: Date) -> Date {
    let elapsed = date.timeIntervalSince(start)
    guard elapsed < Self.duration else {
      return arrival.addingTimeInterval(elapsed - Self.duration)
    }
    let played = 1 - pow(1 - max(0, elapsed / Self.duration), 1.6)
    let next = max(1, playedShares.firstIndex { $0 >= played } ?? Self.stepCount)
    let previousShare = playedShares[next - 1]
    let fraction = (played - previousShare) / (playedShares[next] - previousShare)
    let position = (Double(next - 1) + fraction) / Double(Self.stepCount)
    return arrival.addingTimeInterval(Self.span * (position - 1))
  }

  /// The moment to write at `date`. Minutes that fly by cannot be read, so they
  /// step by ten until time slows down near the present.
  func readableDate(at date: Date) -> Date {
    let sky = skyDate(at: date)
    let speed = skyDate(at: date + 0.1).timeIntervalSince(sky) / 0.1
    guard speed > 12 * 60 else { return sky }
    let step: TimeInterval = 10 * 60
    return Date(
      timeIntervalSinceReferenceDate: (sky.timeIntervalSinceReferenceDate / step).rounded(.down) * step
    )
  }
}
