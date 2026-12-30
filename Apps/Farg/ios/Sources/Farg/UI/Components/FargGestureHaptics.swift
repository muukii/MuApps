//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreHaptics
import Foundation
import QuartzCore

/// Drives Farg's tactile feedback across one direct-touch interaction.
///
/// A light transient marks raw touch-down and normal release. Between those
/// boundaries, a looping Core Haptics player supplies texture whose intensity
/// and sharpness follow finger speed. Callers decide when movement intent has
/// been accepted, allowing a slider to defer all feedback until pan recognition
/// while the Tone Curve can report touch-down immediately. Unsupported hardware,
/// including Simulator, silently no-ops without changing interaction behavior.
@MainActor
final class FargGestureHaptics {

  private enum Constant {
    static let updateInterval: TimeInterval = 1.0 / 30.0
    static let loopDuration: TimeInterval = 1.0
    static let eventIntensity: Float = 0.46
    static let eventSharpness: Float = 0.58
    static let intensityControlBase: Float = 0.18
    static let intensityControlRange: Float = 0.22
    static let sharpnessControlBase: Float = -0.02
    static let sharpnessControlRange: Float = 0.12
  }

  /// The tactile punctuation around tracking, separate from movement texture.
  private enum BoundaryTap {
    case start
    case end

    var intensity: Float {
      switch self {
      case .start: 0.34
      case .end: 0.28
      }
    }

    var sharpness: Float {
      switch self {
      case .start: 0.72
      case .end: 0.62
      }
    }
  }

  private static var sharedEngine: CHHapticEngine?

  private var texturePlayer: (any CHHapticAdvancedPatternPlayer)?
  private var tapPlayer: (any CHHapticPatternPlayer)?
  private var hasActiveTouch = false
  private var isPlayingTexture = false
  private var lastUpdateTimestamp: TimeInterval = 0

  /// Warms the process-wide engine before the first Farg interaction.
  static func prepareSharedEngine() {
    guard isSupported else { return }

    do {
      _ = try runningSharedEngine()
    } catch {
      sharedEngine = nil
    }
  }

  /// Marks raw touch-down without starting movement texture.
  func touchDown() {
    guard Self.isSupported else { return }

    do {
      hasActiveTouch = true
      playBoundaryTap(.start, engine: try runningEngine())
    } catch {
      hasActiveTouch = false
      tapPlayer = nil
    }
  }

  /// Starts continuous texture after the caller accepts movement intent.
  func begin() {
    stopTexturePlayer()
    guard Self.isSupported else { return }

    do {
      let engine = try runningEngine()
      let player = try engine.makeAdvancedPlayer(with: try makeTexturePattern())
      player.loopEnabled = true
      player.loopEnd = Constant.loopDuration
      try player.start(atTime: CHHapticTimeImmediate)
      texturePlayer = player
      isPlayingTexture = true
      lastUpdateTimestamp = 0
      update(speed: 0)
    } catch {
      stopTexturePlayer()
    }
  }

  /// Updates movement texture from absolute local speed in points per second.
  func update(speed: CGFloat) {
    guard isPlayingTexture, let texturePlayer else { return }

    let timestamp = CACurrentMediaTime()
    guard timestamp - lastUpdateTimestamp >= Constant.updateInterval else { return }

    let normalizedSpeed = Float(smoothstep(edge0: 40, edge1: 900, value: speed))
    let intensity = Constant.intensityControlBase + normalizedSpeed * Constant.intensityControlRange
    let sharpness = Constant.sharpnessControlBase + normalizedSpeed * Constant.sharpnessControlRange
    let parameters = [
      CHHapticDynamicParameter(
        parameterID: .hapticIntensityControl,
        value: intensity,
        relativeTime: 0
      ),
      CHHapticDynamicParameter(
        parameterID: .hapticSharpnessControl,
        value: sharpness,
        relativeTime: 0
      ),
    ]

    do {
      try texturePlayer.sendParameters(parameters, atTime: CHHapticTimeImmediate)
      lastUpdateTimestamp = timestamp
    } catch {
      stopTexturePlayer()
    }
  }

  /// Stops movement texture and marks a normally completed lift.
  func end() {
    let shouldPlayEndTap = hasActiveTouch
    stopTexturePlayer()
    hasActiveTouch = false

    guard shouldPlayEndTap, Self.isSupported else { return }
    do {
      playBoundaryTap(.end, engine: try runningEngine())
    } catch {
      tapPlayer = nil
    }
  }

  /// Stops feedback without the normal-release boundary tap.
  func cancel() {
    stopTexturePlayer()
    hasActiveTouch = false
  }

  private static var isSupported: Bool {
    CHHapticEngine.capabilitiesForHardware().supportsHaptics
  }

  private func runningEngine() throws -> CHHapticEngine {
    try Self.runningSharedEngine()
  }

  private static func runningSharedEngine() throws -> CHHapticEngine {
    if let engine = sharedEngine {
      try engine.start()
      return engine
    }

    let engine = try CHHapticEngine()
    engine.isAutoShutdownEnabled = true
    sharedEngine = engine
    try engine.start()
    return engine
  }

  private func playBoundaryTap(_ tap: BoundaryTap, engine: CHHapticEngine) {
    do {
      let player = try engine.makePlayer(with: try makeBoundaryTapPattern(tap))
      try player.start(atTime: CHHapticTimeImmediate)
      tapPlayer = player
    } catch {
      tapPlayer = nil
    }
  }

  private func makeBoundaryTapPattern(_ tap: BoundaryTap) throws -> CHHapticPattern {
    let event = CHHapticEvent(
      eventType: .hapticTransient,
      parameters: [
        CHHapticEventParameter(parameterID: .hapticIntensity, value: tap.intensity),
        CHHapticEventParameter(parameterID: .hapticSharpness, value: tap.sharpness),
      ],
      relativeTime: 0
    )

    return try CHHapticPattern(events: [event], parameters: [])
  }

  private func makeTexturePattern() throws -> CHHapticPattern {
    let event = CHHapticEvent(
      eventType: .hapticContinuous,
      parameters: [
        CHHapticEventParameter(parameterID: .hapticIntensity, value: Constant.eventIntensity),
        CHHapticEventParameter(parameterID: .hapticSharpness, value: Constant.eventSharpness),
        CHHapticEventParameter(parameterID: .attackTime, value: 0),
        CHHapticEventParameter(parameterID: .releaseTime, value: 0.04),
      ],
      relativeTime: 0,
      duration: Constant.loopDuration
    )

    return try CHHapticPattern(events: [event], parameters: [])
  }

  private func stopTexturePlayer() {
    try? texturePlayer?.stop(atTime: CHHapticTimeImmediate)
    texturePlayer = nil
    isPlayingTexture = false
    lastUpdateTimestamp = 0
  }

  private func smoothstep(edge0: CGFloat, edge1: CGFloat, value: CGFloat) -> CGFloat {
    let progress = min(max((value - edge0) / max(edge1 - edge0, 1), 0), 1)
    return progress * progress * (3 - 2 * progress)
  }
}
