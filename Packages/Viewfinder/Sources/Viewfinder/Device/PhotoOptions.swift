import AVFoundation

/// What a camera captures. Fixed for the camera's life.
///
/// The library owns everything around the photo output: the readiness coordinator,
/// `startTrackingCaptureRequest` at the press, the per-request delegate keyed by `uniqueID`,
/// resolving in `didFinishCaptureFor` (the guaranteed last callback), responsive capture and zero
/// shutter lag where supported, rotation, mirroring, and writing the result to disk.
public struct PhotoOptions: Sendable {
  enum Encoding: Sendable, Hashable {
    case jpeg(quality: Double)
    case heif
    case appleProRAW(fallback: PhotoFormat)
  }

  let encoding: Encoding

  /// The escape hatch into `AVCapturePhotoSettings` for what the presets don't cover (Live
  /// Photo, depth, constant color). Called on the main actor for each press, after the library
  /// filled in the format, size, flash, and preview request, and before it tracks the request
  /// for readiness, so the settings exist where Apple's readiness pattern needs them.
  public var customizeSettings: (@MainActor @Sendable (AVCapturePhotoSettings) -> Void)?

  /// JPEG with the orientation written as an EXIF tag instead of redrawing the pixels. Balanced
  /// quality prioritization, flash auto. On macOS the orientation is `.up`, because
  /// `AVCapturePhoto` carries no orientation metadata there.
  public static func jpeg(quality: Double) -> PhotoOptions {
    PhotoOptions(encoding: .jpeg(quality: quality))
  }

  /// HEIF at balanced quality prioritization.
  public static var heif: PhotoOptions {
    PhotoOptions(encoding: .heif)
  }

  /// RAW-only Apple ProRAW (DNG), or `fallback` on devices without ProRAW. Quality
  /// prioritization, a full-size embedded thumbnail (otherwise Photos shows the DNG at low
  /// resolution), and resolutions that exclude deferred-delivery-only sizes. Flash off.
  public static func appleProRAW(fallback: PhotoFormat = .heif) -> PhotoOptions {
    PhotoOptions(encoding: .appleProRAW(fallback: fallback))
  }
}

extension PhotoOptions {
  /// The format a device delivers for these options: ProRAW only where the output offers it.
  func deliveredFormat(supportsProRAW: Bool, supportsHEVC: Bool) -> PhotoFormat {
    switch encoding {
    case .jpeg: .jpeg
    case .heif: supportsHEVC ? .heif : .jpeg
    case .appleProRAW(let fallback): supportsProRAW ? .appleProRAW : (fallback == .heif && !supportsHEVC ? .jpeg : fallback)
    }
  }

  var wantsProRAW: Bool {
    switch encoding {
    case .appleProRAW: true
    case .jpeg, .heif: false
    }
  }

  var jpegQuality: Double? {
    switch encoding {
    case .jpeg(let quality): quality
    case .heif, .appleProRAW: nil
    }
  }

  /// `.jpeg` and `.heif` mean flash auto; a RAW is shot without flash.
  var defaultFlash: FlashMode {
    switch encoding {
    case .jpeg, .heif: .auto
    case .appleProRAW: .off
    }
  }

  /// The output's ceiling, and each press's value under automatic exposure.
  var qualityPrioritization: AVCapturePhotoOutput.QualityPrioritization {
    switch encoding {
    case .jpeg, .heif: .balanced
    case .appleProRAW: .quality
    }
  }

  /// At `.balanced` or higher the photo output may override the device's ISO and exposure
  /// duration (multi-image fusion in a dark scene), so a fixed ISO or shutter speed reaches the
  /// photo only at `.speed`.
  func qualityPrioritization(for exposure: ExposureProgram) -> AVCapturePhotoOutput.QualityPrioritization {
    switch exposure {
    case .automatic: qualityPrioritization
    case .shutterPriority, .isoPriority, .manual: .speed
    }
  }
}
