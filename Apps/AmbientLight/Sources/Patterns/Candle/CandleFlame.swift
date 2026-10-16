import Foundation

/// The light output of a single candle flame as a deterministic function of time.
///
/// A flame in still air burns almost steadily. Most visible flicker comes from
/// air reaching the flame, so the model keeps a calm baseline with very slow
/// wander and adds two draft-driven behaviors:
///
/// - Draft episodes, during which the flame oscillates near its natural
///   flicker frequency of about 10 Hz and loses a little light while it
///   stretches and leans.
/// - Gusts, which pull the light down within tens of milliseconds and let it
///   recover over a fraction of a second with a small overshoot.
///
/// The output is skewed downward: the flame spends most of its time near full
/// output and departs from it in dips. Every term comes from hashed time cells
/// and smooth envelopes, so the signal is continuous, holds no state and can
/// resume from any time.
nonisolated struct CandleFlame: Sendable {

  /// One frame of the flame's light.
  struct Sample: Equatable, Sendable {
    /// Relative luminous output, at most `CandleFlame.maximumIntensity`.
    var intensity: Float
    /// Color temperature change that accompanies the intensity, in kelvin.
    var warmthOffset: Float
    /// Lean of the light, in normalized surface units.
    var sway: SIMD2<Float>
  }

  /// Highest intensity the model produces, used to reserve display headroom.
  static let maximumIntensity: Float = 1.1

  /// Air movement around the flame, from still air (0) to a drafty room (1).
  var draft: Float
  /// Removes the fast oscillation and slows gusts when flashing lights should be dimmed.
  var limitsFlashing: Bool

  init(draft: Float, limitsFlashing: Bool = false) {
    self.draft = draft
    self.limitsFlashing = limitsFlashing
  }

  func sample(at time: Double) -> Sample {
    let draft = Double(min(max(self.draft, 0), 1))
    let air = airMovement(at: time, draft: draft)

    // Convection and the wick change the flame's size over tens of seconds.
    let wander = 0.016 * Self.noise(time * 0.071, seed: 11)
      + 0.010 * Self.noise(time * 0.23, seed: 23)
      + 0.004 * Self.noise(time * 1.3, seed: 37)

    // A disturbed flame flickers near its natural frequency. The phase noise
    // keeps the period irregular, and the harmonic sharpens each pinch-off.
    var oscillation = 0.0
    var lean = 0.0
    if !limitsFlashing {
      let primary = 2 * .pi * 9.6 * time + 3.0 * Self.noise(time * 0.8, seed: 41)
      let secondary = 2 * .pi * 6.3 * time + 2.4 * Self.noise(time * 1.1, seed: 53)
      let envelope = air * (0.6 + 0.4 * Self.noise(time * 2.7, seed: 67))
      oscillation = envelope * (
        0.03 * (sin(primary) + 0.3 * sin(2 * primary + 0.6))
          + 0.017 * sin(secondary)
      )
      lean = envelope * 0.006 * sin(primary)
    }

    let gust = gusts(at: time, draft: draft)

    let intensity = 1 + wander + oscillation - 0.07 * air - gust.dip + gust.ring
    let clamped = Float(min(max(intensity, 0.35), Double(Self.maximumIntensity)))

    let sway = SIMD2<Float>(
      Float(air * 0.02 * Self.noise(time * 0.37, seed: 71) + lean),
      Float(air * 0.008 + gust.dip * 0.02)
    )

    return Sample(
      intensity: clamped,
      // A dimmed, disturbed flame burns slightly redder.
      warmthOffset: min(max(90 * (clamped - 1), -70), 15),
      sway: sway
    )
  }

  // MARK: - Air movement

  private static let episodeCell = 7.0

  /// Strength of the air reaching the flame, from 0 to 1.
  private func airMovement(at time: Double, draft: Double) -> Double {
    let cell = Int64(floor(time / Self.episodeCell))
    // Episodes last less than one cell, so only the current and previous
    // cells can contribute.
    let strongest = max(
      episode(in: cell - 1, at: time, draft: draft),
      episode(in: cell, at: time, draft: draft)
    )
    // A drafty room never settles completely.
    let background = draft * 0.22
      * (0.55 + 0.45 * Self.noise(time * 0.31, seed: 83))
    return min(1, max(strongest, background))
  }

  private func episode(in cell: Int64, at time: Double, draft: Double) -> Double {
    // A soft gate fades episodes in and out while the draft setting changes.
    let gate = Self.saturate((draft * 0.85 - Self.hash(cell, seed: 101)) / 0.08)
    guard gate > 0 else { return 0 }

    let start = (Double(cell) + Self.hash(cell, seed: 211)) * Self.episodeCell
    let duration = 1.6 + 4.8 * Self.hash(cell, seed: 307)
    let elapsed = time - start
    guard elapsed > 0, elapsed < duration else { return 0 }

    let strength = 0.35 + 0.65 * Self.hash(cell, seed: 401)
    return gate * strength
      * Self.smoothstep(0, 0.35, elapsed)
      * (1 - Self.smoothstep(duration - 1.2, duration, elapsed))
  }

  // MARK: - Gusts

  private static let gustCell = 1.5

  /// Sudden losses of light and the overshoot as the flame recovers.
  private func gusts(at time: Double, draft: Double) -> (dip: Double, ring: Double) {
    let cell = Int64(floor(time / Self.gustCell))
    var dip = 0.0
    var ring = 0.0

    // A gust is faded out by three seconds, and every gust that can still be
    // inside that window starts in one of the last three cells.
    for index in (cell - 2)...cell {
      let start = (Double(index) + Self.hash(index, seed: 503)) * Self.gustCell
      let elapsed = time - start
      guard elapsed > 0 else { continue }

      let probability = draft * (0.06 + 0.6 * airMovement(at: start, draft: draft))
      let gate = Self.saturate((probability - Self.hash(index, seed: 601)) / 0.03)
      guard gate > 0 else { continue }

      let depth = gate * (0.10 + 0.22 * Self.hash(index, seed: 701))
        * (limitsFlashing ? 0.4 : 1)
      let attack = limitsFlashing ? 0.25 : 0.05
      let recovery = 0.3 + 0.35 * Self.hash(index, seed: 809)
      let window = 1 - Self.smoothstep(2.4, 3.0, elapsed)

      dip += depth * (1 - exp(-elapsed / attack)) * exp(-elapsed / recovery) * window
      if !limitsFlashing {
        ring += depth * 0.22 * exp(-elapsed / 0.45) * sin(2 * .pi * 4.2 * elapsed)
          * Self.smoothstep(0, 0.12, elapsed) * window
      }
    }
    return (dip, ring)
  }

  // MARK: - Deterministic noise

  /// Uniform value in 0..<1 for a time cell, independent for each seed.
  private static func hash(_ cell: Int64, seed: UInt64) -> Double {
    var value = UInt64(bitPattern: cell) &+ seed &* 0x9E37_79B9_7F4A_7C15
    value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
    value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
    value ^= value >> 31
    return Double(value >> 11) / Double(UInt64(1) << 53)
  }

  /// Smooth value noise in -1...1 with continuous first and second derivatives.
  private static func noise(_ time: Double, seed: UInt64) -> Double {
    let cell = floor(time)
    let fraction = time - cell
    let blend = fraction * fraction * fraction
      * (fraction * (fraction * 6 - 15) + 10)
    let index = Int64(cell)
    let lower = hash(index, seed: seed)
    let upper = hash(index + 1, seed: seed)
    return (lower + (upper - lower) * blend) * 2 - 1
  }

  private static func smoothstep(_ edge0: Double, _ edge1: Double, _ value: Double) -> Double {
    let t = saturate((value - edge0) / (edge1 - edge0))
    return t * t * (3 - 2 * t)
  }

  private static func saturate(_ value: Double) -> Double {
    min(max(value, 0), 1)
  }
}
