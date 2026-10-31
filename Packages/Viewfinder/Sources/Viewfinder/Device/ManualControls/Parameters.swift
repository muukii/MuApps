public struct ISO: CameraParameter {
  public var rawValue: Double
  public init(_ rawValue: Double) { self.rawValue = rawValue }
  public static let scale = ParameterScale.logarithmic
  /// Third stops: 25, 32, 40, 50, 64, 80, 100, 125, 160, 200, ...
  public static func stops(in range: ClosedRange<ISO>) -> [ISO] { fatalError("not implemented") }
  public func formatted() -> String { fatalError("not implemented") }
}

/// Exposure duration in seconds.
public struct ShutterSpeed: CameraParameter {
  public var rawValue: Double
  public init(_ rawValue: Double) { self.rawValue = rawValue }
  public static let scale = ParameterScale.logarithmic
  /// The third-stop series photographers know: 1/8000 ... 1/250, 1/200, 1/160 ... 1".
  public static func stops(in range: ClosedRange<ShutterSpeed>) -> [ShutterSpeed] { fatalError("not implemented") }
  public func formatted() -> String { fatalError("not implemented") }
}

/// Exposure compensation in EV.
public struct ExposureBias: CameraParameter {
  public var rawValue: Double
  public init(_ rawValue: Double) { self.rawValue = rawValue }
  public static let scale = ParameterScale.linear
  public static func stops(in range: ClosedRange<ExposureBias>) -> [ExposureBias] { fatalError("not implemented") }
  public func formatted() -> String { fatalError("not implemented") }
}

/// White-balance color temperature.
public struct Kelvin: CameraParameter {
  public var rawValue: Double
  public init(_ rawValue: Double) { self.rawValue = rawValue }
  public static let scale = ParameterScale.reciprocal
  /// The system presets: tungsten, fluorescent, daylight, cloudy, shade.
  public static func stops(in range: ClosedRange<Kelvin>) -> [Kelvin] { fatalError("not implemented") }
  public func formatted() -> String { fatalError("not implemented") }
}

/// White-balance tint, green (negative) to magenta (positive).
public struct Tint: CameraParameter {
  public var rawValue: Double
  public init(_ rawValue: Double) { self.rawValue = rawValue }
  public static let scale = ParameterScale.linear
  public static func stops(in range: ClosedRange<Tint>) -> [Tint] { fatalError("not implemented") }
  public func formatted() -> String { fatalError("not implemented") }
}

/// Lens position, 0 (nearest) to 1 (farthest), as `AVCaptureDevice.lensPosition` reports it.
public struct LensPosition: CameraParameter {
  public var rawValue: Double
  public init(_ rawValue: Double) { self.rawValue = rawValue }
  public static let scale = ParameterScale.linear
  public static func stops(in range: ClosedRange<LensPosition>) -> [LensPosition] { fatalError("not implemented") }
  public func formatted() -> String { fatalError("not implemented") }
}

/// Zoom on the Camera app's scale (display zoom), not the device's `videoZoomFactor`.
public struct ZoomFactor: CameraParameter {
  public var rawValue: Double
  public init(_ rawValue: Double) { self.rawValue = rawValue }
  public static let scale = ParameterScale.logarithmic
  /// The lens stops' display zooms.
  public static func stops(in range: ClosedRange<ZoomFactor>) -> [ZoomFactor] { fatalError("not implemented") }
  public func formatted() -> String { fatalError("not implemented") }
}
