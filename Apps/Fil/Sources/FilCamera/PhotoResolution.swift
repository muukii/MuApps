import CoreMedia

/// A maximum photo size the capture screen can offer, such as 12 MP or 48 MP.
public struct PhotoResolution: Hashable, Sendable {

  public let width: Int32
  public let height: Int32

  public init(width: Int32, height: Int32) {
    self.width = width
    self.height = height
  }

  /// The size in whole megapixels, truncated the way Apple labels sensors:
  /// 8064 × 6048 is 48.8 million pixels, which people know as 48 MP.
  public var megapixels: Int {
    pixelCount / 1_000_000
  }

  var pixelCount: Int {
    Int(width) * Int(height)
  }

  var dimensions: CMVideoDimensions {
    CMVideoDimensions(width: width, height: height)
  }
}

extension PhotoResolution {

  /// Derives the sizes to offer from a device format's supported maximum
  /// photo dimensions.
  ///
  /// At most two sizes are offered, matching the system Camera app's ProRAW
  /// choices: the largest standard size of about 12 MP and the largest size
  /// overall, such as 48 MP.
  static func captureResolutions(
    fromSupportedMaxPhotoDimensions supportedDimensions: [CMVideoDimensions]
  ) -> [PhotoResolution] {

    let sortedResolutions = Set(
      supportedDimensions
        .map { PhotoResolution(width: $0.width, height: $0.height) }
        .filter { $0 != deferredDeliveryOnly }
    )
    .sorted { $0.pixelCount < $1.pixelCount }

    guard let largest = sortedResolutions.last else {
      return []
    }

    guard
      let standard = sortedResolutions.last(where: {
        $0.pixelCount <= standardPixelCountLimit
      }),
      standard != largest
    else {
      return [largest]
    }

    return [standard, largest]
  }

  /// AVFoundation only services 24 MP through deferred photo delivery, which
  /// RAW captures can't use.
  private static let deferredDeliveryOnly = PhotoResolution(width: 5712, height: 4284)

  /// Slightly above 4032 × 3024 so the familiar 12 MP size counts as standard.
  private static let standardPixelCountLimit = 12_500_000
}
