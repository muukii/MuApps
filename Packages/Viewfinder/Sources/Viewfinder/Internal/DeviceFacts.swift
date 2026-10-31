/// What the engine knows about the hardware, as plain values the camera composes its public
/// state from. Published after discovery and again after every lens change.
struct DeviceFacts: Sendable, Hashable {
  var positions: [CameraPosition] = []
  /// Every lens at every position, in zoom order.
  var lenses: [CameraLens] = []
  /// The system default camera's lens, where `.unspecified` starts.
  var defaultLensID: CameraLens.ID?
  var connected: ConnectedDevice?
}

/// What the connected camera supports and offers.
struct ConnectedDevice: Sendable, Hashable {
  var lensID: CameraLens.ID
  var ranges: ControlRanges
  var support: ControlSupport
  var photo: PhotoFacts
}

struct ControlRanges: Sendable, Hashable {
  var iso: ClosedRange<ISO>
  var shutterSpeed: ClosedRange<ShutterSpeed>
  var bias: ClosedRange<ExposureBias>
  var temperature: ClosedRange<Kelvin>
  var tint: ClosedRange<Tint>
  var lensPosition: ClosedRange<LensPosition>
  /// The device's own factor range; `ZoomMapping` puts it on the display scale per lens.
  var videoZoomFactor: ClosedRange<Double>

  /// Plausible limits for a control nobody can adjust yet: before discovery, and on devices that
  /// report none (a Mac).
  static let placeholder = ControlRanges(
    iso: ISO(32)...ISO(3200),
    shutterSpeed: ShutterSpeed(1 / 8000)...ShutterSpeed(1),
    bias: ExposureBias(-2)...ExposureBias(2),
    temperature: Kelvin(3000)...Kelvin(8000),
    tint: Tint(-150)...Tint(150),
    lensPosition: LensPosition(0)...LensPosition(1),
    videoZoomFactor: 1...1
  )
}

struct ControlSupport: Sendable, Hashable {
  var customExposure = false
  var exposureBias = false
  var lensPositionLock = false
  var whiteBalanceLock = false
  var zoom = false
  var focusPoint = false

  static let none = ControlSupport()
  static let everything = ControlSupport(
    customExposure: true,
    exposureBias: true,
    lensPositionLock: true,
    whiteBalanceLock: true,
    zoom: true,
    focusPoint: true
  )
}

/// The photo side of the connected device.
struct PhotoFacts: Sendable, Hashable {
  /// What the device delivers for the camera's options: ProRAW, or the fallback.
  var format: PhotoFormat
  /// Ascending.
  var resolutions: [PhotoResolution]
  var output: PhotoOutputFacts
}

/// What the photo output offers for the connected device, read on the session queue and used on
/// the main actor to build each press's settings.
struct PhotoOutputFacts: Sendable, Hashable {
  /// The Apple ProRAW pixel format, when the output offers one.
  var rawPixelFormat: UInt32?
  var hasHEVC = false
  var previewPixelFormat: UInt32?
  /// `AVVideoCodecType.rawValue` of the first codec a DNG can embed its thumbnail in.
  var rawThumbnailCodec: String?
  var flashModes: Set<FlashMode> = []
  /// The output's own ceiling; a press never asks for more.
  var maxDimensions: PhotoResolution?
}

/// The device's live values, every one optional until the device reports it.
struct DeviceReadings: Sendable, Hashable {
  var iso: ISO?
  var shutterSpeed: ShutterSpeed?
  var bias: ExposureBias?
  /// `exposureTargetOffset`: the light meter under manual exposure.
  var exposureOffset: Double?
  var temperature: Kelvin?
  var tint: Tint?
  var lensPosition: LensPosition?
  var videoZoomFactor: Double?
  var isAdjustingExposure = false
  var isAdjustingFocus = false
  var isAdjustingWhiteBalance = false
  var isRampingZoom = false
}
