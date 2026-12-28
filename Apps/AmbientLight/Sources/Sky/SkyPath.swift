import CoreGraphics
import Foundation
import simd

/// How much the look of the light changes along the times the ruler reaches.
///
/// The sky changes little for hours and then all at once around sunrise and
/// sunset. Moving along this path instead of along the clock gives every change
/// of the light its share of the way.
nonisolated struct SkyPath: Sendable {

  private static let step: TimeInterval = 600

  /// The change of the look from the earliest time to each step.
  private let distances: [Double]

  init(present: Date, coordinate: GeographicCoordinate) {
    var distances = [0.0]
    var previous: [SIMD3<Double>]?
    for shift in stride(from: -SkyClock.reach, through: SkyClock.reach, by: Self.step) {
      let look = Self.look(at: present.addingTimeInterval(shift), coordinate: coordinate)
      if let previous {
        let change = zip(previous, look).map { simd_distance($0, $1) }.reduce(0, +)
        // Even an unchanging night takes some of the way, so each distance
        // stands for one time only.
        distances.append(distances[distances.count - 1] + change / Double(look.count) + 0.001)
      }
      previous = look
    }
    self.distances = distances
  }

  func distance(at shift: TimeInterval) -> Double {
    let position = (shift + SkyClock.reach) / Self.step
    let index = min(max(Int(position), 0), distances.count - 2)
    return distances[index]
      + (distances[index + 1] - distances[index]) * (position - Double(index))
  }

  func shift(at distance: Double) -> TimeInterval {
    let upper = distances.firstIndex { $0 > distance } ?? distances.count - 1
    let index = max(upper - 1, 0)
    let share = (distance - distances[index]) / (distances[index + 1] - distances[index])
    return (Double(index) + share) * Self.step - SkyClock.reach
  }

  /// The colors at five points of a coarse picture of the light, in Oklab.
  private static func look(at date: Date, coordinate: GeographicCoordinate) -> [SIMD3<Double>] {
    let composition = SkyComposition(
      sky: SkyEphemeris(date: date, coordinate: coordinate),
      coordinate: coordinate,
      size: CGSize(width: 1, height: 2)
    )
    let moonPresence = Double(composition.moonPresence)
    let direction = simd_mix(
      SIMD2<Double>(composition.sunDirection),
      SIMD2<Double>(composition.moonDirection),
      SIMD2(repeating: moonPresence)
    )
    let fill = simd_mix(Double(composition.sunFill), Double(composition.moonFill), moonPresence)
    let points: [SIMD2<Double>] = [[0, 0], [0, 1], [0, -1], [0.6, 0], [-0.6, 0]]
    let stops = composition.palette.stops

    return points.map { point in
      let light = (simd_dot(point, direction) + 2 * fill - 1) * 1.5 + 0.5
      let position = min(max(light, 0), 1) * Double(stops.count - 1)
      let index = min(Int(position), stops.count - 2)
      return stops[index] + (stops[index + 1] - stops[index]) * (position - Double(index))
    }
  }
}
