import Foundation
import simd

/// The pattern the light sways in, which is another one every day.
///
/// The date alone decides it, so it is the same all day, in the app and in its
/// widget. How fast the light moves does not depend on it.
nonisolated struct SkyPattern: Equatable, Sendable {

  /// The number of the day on the local calendar, from which its noise is made.
  let day: Int

  /// How far the pattern has unfolded, from 0 to 1.
  ///
  /// At midnight only the breath of the light is left, which is alike every day,
  /// so one day can hand over to the next unseen. Two minutes keep the light from
  /// ever moving faster than usual.
  let strength: Float

  init(date: Date, timeZone: TimeZone = .current) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let hours = calendar.dateInterval(of: .day, for: date)!

    // `ordinality(of: .day, in: .era, for:)` starts its days at midnight in
    // Greenwich, whatever the time zone of the calendar.
    let start = hours.start.timeIntervalSinceReferenceDate
      + Double(timeZone.secondsFromGMT(for: hours.start))
    day = Int((start / 86_400).rounded(.down))

    let distance = min(date.timeIntervalSince(hours.start), hours.end.timeIntervalSince(date))
    strength = Float(smoothstep(0, 120, distance))
  }

  /// How much each of the three waves in the border bends it, where the sign
  /// tells the side.
  ///
  /// The noise alone would leave much the same S on the display every day. These
  /// irrational steps never repeat, and set one day far apart from the next.
  var bends: SIMD3<Float> {
    let step = SIMD3(0.5497004779019703, 0.6710436067037893, 0.8191725133961645)
    let side = simd_fract(Double(day) * step) * 2 - 1
    return SIMD3<Float>(simd_sign(side) * (0.55 + 0.65 * abs(side)))
  }
}
