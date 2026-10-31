import Foundation

public enum PhotoFormat: Sendable, Hashable {
  case jpeg
  case heif
  case appleProRAW

  /// "JPEG", "HEIF", "ProRAW".
  public var label: String {
    switch self {
    case .jpeg: "JPEG"
    case .heif: "HEIF"
    case .appleProRAW: "ProRAW"
    }
  }
}

public enum FlashMode: Sendable, Hashable {
  case off
  case on
  case auto
}

public struct PhotoResolution: Sendable, Hashable, Identifiable {
  public let width: Int
  public let height: Int

  public init(width: Int, height: Int) {
    self.width = width
    self.height = height
  }

  public var id: Int { width * height }
  /// "12 MP", "48 MP". Below 1 MP, one decimal: "0.3 MP".
  public var label: String {
    let megapixels = Double(width) * Double(height) / 1_000_000
    return megapixels < 1
      ? Notation.fixed(megapixels, decimals: 1) + " MP"
      : Notation.fixed(megapixels, decimals: 0) + " MP"
  }
}

/// Resolved against the lens connected when the press reaches the photo output, never earlier,
/// so a lens switch right before the shutter can't leave a size the new lens doesn't support.
public enum ResolutionPreference: Sendable, Hashable, CaseIterable {
  /// About 12 MP.
  case standard
  /// The largest size the lens delivers without deferred processing.
  case full
}

/// The photo side of a camera. `resolution` and `flash` are intents; the rest belongs to the
/// camera and is filled once a scope has configured the session.
public struct PhotoState: Sendable, Hashable {
  /// What the connected device actually delivers: ProRAW, or the fallback. `nil` until
  /// configured.
  public internal(set) var format: PhotoFormat?
  /// The sizes the connected lens can deliver, ascending.
  public internal(set) var resolutions: [PhotoResolution]
  public var resolution: ResolutionPreference
  public var flash: FlashMode

  public init(format: PhotoFormat? = nil, resolutions: [PhotoResolution] = [], resolution: ResolutionPreference = .full, flash: FlashMode = .off) {
    self.format = format
    self.resolutions = resolutions
    self.resolution = resolution
    self.flash = flash
  }

  /// The size the shutter uses for `preference` on the connected lens, so a picker can label each
  /// choice with the size it takes. Two preferences resolve to the same size on a lens with one
  /// size. `nil` until configured.
  public func resolution(for preference: ResolutionPreference) -> PhotoResolution? {
    preference.resolve(in: resolutions)
  }
}
