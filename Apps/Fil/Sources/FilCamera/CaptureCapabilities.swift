/// The file format a capture produces.
public enum CaptureFormat: Hashable, Sendable {
  /// Apple ProRAW, written as a Linear DNG.
  case proRAW
  /// A processed HEIF photo, used on iPhones without Apple ProRAW.
  case heif
}

/// Which of the connected camera's sizes to capture. A preference rather
/// than a fixed size, because each camera offers its own sizes.
public enum ResolutionPreference: Hashable, Sendable {
  /// About 12 MP.
  case standard
  /// The camera's largest size, such as 48 MP.
  case full

  /// Picks this preference's size from a camera's ascending sizes.
  public func resolution(in resolutions: [PhotoResolution]) -> PhotoResolution? {
    switch self {
    case .standard:
      return resolutions.first
    case .full:
      return resolutions.last
    }
  }
}

/// What the connected camera can capture at the selected lens stop.
struct LensCapabilities: Hashable, Sendable {
  let format: CaptureFormat
  /// Sizes in ascending order. A crop stop only offers the standard size.
  let resolutions: [PhotoResolution]
}
