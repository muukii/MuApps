import Foundation

public enum ParameterScale: Sendable, Hashable {
  /// Exposure bias, tint, lens position.
  case linear
  /// ISO, shutter speed, zoom. Equal slider steps are equal stops.
  case logarithmic
  /// Color temperature. Equal slider steps are equal mireds, which is how the eye judges a
  /// white-balance shift.
  case reciprocal
}

/// A camera parameter in its own unit. Distinct types keep an ISO from reaching the shutter
/// speed control.
public protocol CameraParameter: Sendable, Hashable, Comparable {
  init(_ rawValue: Double)
  var rawValue: Double { get }
  static var scale: ParameterScale { get }
  /// Conventional stops inside `range`: detents, Camera Control values, tick marks.
  static func stops(in range: ClosedRange<Self>) -> [Self]
  /// Camera notation: "ISO 400", "1/250", "0.5\"", "5600K", "+0.7", "2×".
  func formatted() -> String
}

extension CameraParameter {
  public static func < (lhs: Self, rhs: Self) -> Bool {
    lhs.rawValue < rhs.rawValue
  }

  /// `value` on this parameter's perceptual scale: 0 at `range.lowerBound`, 1 at the upper.
  /// Pure, so the slider mapping is unit-tested without a camera.
  public static func position(of value: Self, in range: ClosedRange<Self>) -> Double {
    // TODO: switch scale {
    //   case .linear:      (v - lo) / (hi - lo)
    //   case .logarithmic: log2(v / lo) / log2(hi / lo)
    //   case .reciprocal:  (1/lo - 1/v) / (1/lo - 1/hi)   // mireds, increasing with Kelvin
    // } clamped to 0...1
    fatalError("not implemented")
  }

  public static func value(at position: Double, in range: ClosedRange<Self>) -> Self {
    // TODO: the inverse of `position(of:in:)`.
    fatalError("not implemented")
  }
}
