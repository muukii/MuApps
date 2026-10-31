import Foundation
import Observation
import SwiftUI

/// The device layer: a photo camera as an observable value store. State to read, intents to
/// write, and one method for the one thing that isn't state, pressing the shutter from code.
///
/// Create one in `@State` (its initializer has no side effects; discovery and configuration
/// wait for a `.camera(_:)` scope). Every capture is a `Photo`, so the camera is not generic and
/// the scope can put it in the environment, where any view below reads it with
/// `@Environment(Camera.self)`.
///
/// Every write is an intent. The camera reflects it at once, and one ordered lane carries it to
/// the session queue, which applies the difference to the device. Intents and shutter presses
/// enter the lane synchronously on the main actor, so they reach the device in the order the
/// person made them: a lens tapped just before the shutter is honored, and a focus tap lands
/// before the next capture.
@MainActor
@Observable
public final class Camera {

  // MARK: State

  /// Starts as `.accessDenied` when access is already denied (read synchronously at init, which
  /// shows no UI), so a denied screen never flashes an empty preview first.
  public private(set) var status: CameraStatus
  /// The positions this device has. Empty until the first scope discovers devices.
  public var availablePositions: [CameraPosition] {
    facts.positions
  }
  /// The lenses at the current position, in zoom order. Empty until discovery.
  public var lenses: [CameraLens] {
    let position = position
    return facts.lenses.filter { $0.position == position }
  }
  /// Derived at every read from the press machine, readiness, the photos in flight, the capture
  /// count, the status, and the scope's gate, so no stored copy can disagree.
  public var shutter: ShutterState {
    ShutterDerivation.state(
      status: status,
      allowsCapture: allowsCapture,
      readiness: readiness,
      owner: machine.owner,
      photosInFlight: photosInFlight,
      captureCount: captureCount
    )
  }
  public private(set) var hardwareControlsAppearance: HardwareControlsAppearance = .inactive
  /// A failure that didn't end the session. Set it to nil to dismiss.
  public var failure: CameraFailure?

  // MARK: Intents

  /// The selected position. Setting it selects that position's default lens. On macOS, and
  /// whenever the requested position doesn't exist, the camera uses `.unspecified`.
  public var position: CameraPosition {
    get { lens?.position ?? intent.position }
    set {
      let resolved = LensResolution.position(requested: newValue, available: facts.positions)
      let lens = LensResolution.defaultLens(at: resolved, in: facts.lenses, preferredID: facts.defaultLensID)
      guard resolved != intent.position || lens?.id != intent.lensID else { return }
      updateIntent {
        $0.position = resolved
        $0.lensID = lens?.id
        $0.zoom = nil
      }
    }
  }

  public var canFlip: Bool {
    availablePositions.contains(.front) && availablePositions.contains(.back)
  }

  /// The selected lens, `nil` until discovery. It changes at once; the input swap follows on the
  /// session queue, and the preview keeps its rotation across the swap.
  public var lens: CameraLens? {
    get { LensResolution.lens(for: intent, in: facts.lenses, preferredID: facts.defaultLensID) }
    set {
      guard let newValue, newValue.id != intent.lensID else { return }
      updateIntent {
        $0.lensID = newValue.id
        $0.position = newValue.position
        $0.zoom = nil
      }
    }
  }

  /// Resolution and flash to write; format and resolutions to read. Only the settable fields are
  /// read on write.
  public var photo: PhotoState {
    get {
      PhotoState(
        format: facts.connected?.photo.format,
        resolutions: facts.connected?.photo.resolutions ?? [],
        resolution: photoResolution,
        flash: flash
      )
    }
    set {
      photoResolution = newValue.resolution
      flash = newValue.flash
    }
  }

  public var exposure: ExposureControls {
    get {
      let program = intent.exposure
      let ranges = ranges
      let adjustable: ControlAvailability = support.customExposure ? .adjustable : .unsupported
      let isoReading = readings.iso ?? ISO(100).clamped(to: ranges.iso)
      let speedReading = readings.shutterSpeed ?? ShutterSpeed(1 / 60).clamped(to: ranges.shutterSpeed)
      let biasReading: ExposureBias
      let biasAvailability: ControlAvailability
      if program.isManual {
        biasReading = ExposureBias(readings.exposureOffset ?? 0)
        biasAvailability = .metering
      } else {
        biasReading = readings.bias ?? intent.bias.clamped(to: ranges.bias)
        biasAvailability = support.exposureBias ? .adjustable : .unsupported
      }
      return ExposureControls(
        iso: ManualControl(
          value: (program.isoTarget ?? isoReading).clamped(to: ranges.iso),
          range: ranges.iso,
          isAutomatic: program.isoTarget == nil,
          reading: isoReading,
          availability: adjustable,
          isAdjusting: readings.isAdjustingExposure
        ),
        shutterSpeed: ManualControl(
          value: (program.shutterSpeedTarget ?? speedReading).clamped(to: ranges.shutterSpeed),
          range: ranges.shutterSpeed,
          isAutomatic: program.shutterSpeedTarget == nil,
          reading: speedReading,
          availability: adjustable,
          isAdjusting: readings.isAdjustingExposure
        ),
        bias: ManualControl(
          value: program.isManual ? biasReading : intent.bias.clamped(to: ranges.bias),
          range: ranges.bias,
          supportsAutomatic: false,
          reading: biasReading,
          availability: biasAvailability
        )
      )
    }
    set {
      let current = exposure
      let ranges = ranges
      let program = newValue.program != current.program
        ? newValue.program.clamped(iso: ranges.iso, shutterSpeed: ranges.shutterSpeed)
        : nil
      var bias: ExposureBias?
      if case .adjustable = current.bias.availability, newValue.bias.value != current.bias.value {
        bias = newValue.bias.value.clamped(to: ranges.bias)
      }
      guard program != nil || bias != nil else { return }
      updateIntent {
        if let program { $0.exposure = program }
        if let bias { $0.bias = bias }
      }
    }
  }

  public var whiteBalance: WhiteBalanceControls {
    get {
      let ranges = ranges
      let locked: (temperature: Kelvin, tint: Tint)? =
        if case .locked(let temperature, let tint) = intent.whiteBalance { (temperature, tint) } else { nil }
      let temperatureReading = readings.temperature ?? locked?.temperature ?? Kelvin(5500).clamped(to: ranges.temperature)
      let tintReading = readings.tint ?? locked?.tint ?? Tint(0).clamped(to: ranges.tint)
      let availability: ControlAvailability = support.whiteBalanceLock ? .adjustable : .unsupported
      return WhiteBalanceControls(
        temperature: ManualControl(
          value: (locked?.temperature ?? temperatureReading).clamped(to: ranges.temperature),
          range: ranges.temperature,
          isAutomatic: locked == nil,
          reading: temperatureReading,
          availability: availability,
          isAdjusting: readings.isAdjustingWhiteBalance
        ),
        tint: ManualControl(
          value: (locked?.tint ?? tintReading).clamped(to: ranges.tint),
          range: ranges.tint,
          isAutomatic: locked == nil,
          reading: tintReading,
          availability: availability,
          isAdjusting: readings.isAdjustingWhiteBalance
        )
      )
    }
    set {
      let ranges = ranges
      let target: DeviceIntent.WhiteBalance =
        newValue.temperature.isAutomatic && newValue.tint.isAutomatic
        ? .automatic
        : .locked(newValue.temperature.value.clamped(to: ranges.temperature), newValue.tint.value.clamped(to: ranges.tint))
      guard target != intent.whiteBalance else { return }
      updateIntent { $0.whiteBalance = target }
    }
  }

  /// Automatic is continuous autofocus. A target locks focus at that lens position.
  public var focus: ManualControl<LensPosition> {
    get {
      let range = ranges.lensPosition
      let locked: LensPosition? = if case .locked(let position) = intent.focus { position } else { nil }
      let reading = readings.lensPosition ?? locked ?? LensPosition(0.5).clamped(to: range)
      return ManualControl(
        value: (locked ?? reading).clamped(to: range),
        range: range,
        isAutomatic: locked == nil,
        reading: reading,
        availability: support.lensPositionLock ? .adjustable : .unsupported,
        isAdjusting: readings.isAdjustingFocus
      )
    }
    set {
      let current = focus
      if newValue.isAutomatic {
        guard !current.isAutomatic else { return }
        updateIntent { $0.focus = .continuous }
      } else if current.isAutomatic || newValue.value != current.value {
        let target = newValue.value.clamped(to: ranges.lensPosition)
        updateIntent { $0.focus = .locked(target) }
      }
    }
  }

  /// On the Camera app's scale. Never automatic.
  public var zoom: ManualControl<ZoomFactor> {
    get {
      guard let lens else {
        return ManualControl(value: ZoomFactor(1), range: ZoomFactor(1)...ZoomFactor(1), supportsAutomatic: false, availability: .unsupported)
      }
      let range = ZoomMapping.displayRange(deviceRange: ranges.videoZoomFactor, lens: lens)
      let target = ZoomMapping.target(intent.zoom, lens: lens).clamped(to: range)
      let reading = readings.videoZoomFactor.map { ZoomFactor(ZoomMapping.displayZoom(videoZoomFactor: $0, lens: lens)) }
      return ManualControl(
        value: target,
        range: range,
        supportsAutomatic: false,
        reading: reading ?? target,
        availability: support.zoom ? .adjustable : .unsupported,
        isAdjusting: readings.isRampingZoom
      )
    }
    set {
      let current = zoom
      let target = newValue.value.clamped(to: current.range)
      guard target != current.value else { return }
      updateIntent { $0.zoom = target }
    }
  }

  /// Where a tap asked the camera to focus and expose. Setting it runs a one-shot autofocus and
  /// auto exposure at that point with subject-area monitoring on. When the subject area changes
  /// the camera returns to continuous autofocus and exposure at the center and sets this back to
  /// `nil`, so a focus indicator drawn from it disappears at exactly the right moment.
  public var focusPoint: DevicePoint? {
    get {
      if case .point(let point) = intent.focus { point } else { nil }
    }
    set {
      if let newValue {
        updateIntent {
          $0.focus = .point(newValue)
          $0.focusTap += 1
        }
      } else if case .point = intent.focus {
        updateIntent { $0.focus = .continuous }
      }
    }
  }

  // MARK: Actions

  /// Takes a photo from code when the shutter is ready: a self-timer, an App Intent, a keyboard
  /// shortcut. VoiceOver's action on `Shutter` is this same press. It is ignored while another
  /// source holds the shutter.
  public func activateShutter() {
    receive(.activate)
  }

  // MARK: Initialization

  /// The camera a screen will use. Nothing runs until a `.camera(_:)` scope starts it.
  public init(
    photo: PhotoOptions = .heif,
    position: CameraPosition = .back,
    lenses: LensSelection = .wide,
    mirroring: Mirroring = .matchesPreview,
    hardwareControls: [HardwareControl] = [],
    source: CameraSource = .automatic
  ) {
    let backend = BackendKind.select(source)
    self.backend = backend
    self.configuration = EngineConfiguration(photo: photo, lensSelection: lenses, mirroring: mirroring, hardwareControls: hardwareControls)
    let intent = DeviceIntent(position: position)
    self.intent = intent
    self.lane = CommandLane(intent: intent)
    self.flash = photo.defaultFlash
    self.photoResolution = .full
    switch (backend.needsAuthorization, CameraAuthorization.status) {
    case (true, .denied), (true, .restricted):
      self.status = .accessDenied
    case (true, .authorized), (true, .notDetermined), (false, _):
      self.status = .available(.stopped)
    }
  }

  // MARK: Internals

  /// Set by the scope. Hardware and on-screen presses both honor it.
  var allowsCapture: Bool = true
  /// The newest delivery closure from the scope, `nil` for a preview-only scope. A photo that
  /// began always delivers here, even after the scope disappeared: the in-flight work retains
  /// the camera.
  @ObservationIgnored var deliver: (@MainActor (Photo) async -> Void)?

  @ObservationIgnored let previewSource = PreviewSource()
  @ObservationIgnored private let backend: BackendKind
  @ObservationIgnored private let configuration: EngineConfiguration
  @ObservationIgnored private let lane: CommandLane
  @ObservationIgnored private var readinessTracker: (any ReadinessTracking)?
  @ObservationIgnored private var engineTask: Task<Void, Never>?
  /// Scopes running this camera right now; a quick dismiss and re-present overlap for a moment.
  @ObservationIgnored private var activeRuns = 0
  /// `.start` was sent and no `.stop` since.
  @ObservationIgnored private var isStarted = false

  /// Everything asked of the device. Only the setters above write it.
  private var intent: DeviceIntent
  private var facts = DeviceFacts()
  private var readings = DeviceReadings()
  private var readiness: ShutterState.Phase = .unavailable
  private var machine = ShutterMachine.State()
  private var photosInFlight = 0
  private var captureCount = 0
  private var photoResolution: ResolutionPreference
  private var flash: FlashMode

  private var ranges: ControlRanges {
    facts.connected?.ranges ?? .placeholder
  }

  private var support: ControlSupport {
    facts.connected?.support ?? .none
  }

  private func updateIntent(_ update: (inout DeviceIntent) -> Void) {
    update(&intent)
    lane.updateIntent(update)
  }

  /// Runs the camera until the calling task is cancelled, then stops it. Only the scope calls
  /// this. A second scope's run joins the first one: the session starts once, and stops when the
  /// last scope's task is cancelled, so a quick dismiss and re-present converges on a running
  /// session instead of racing start against stop.
  func run() async {
    if case .unavailable = status { return }
    activeRuns += 1
    defer {
      activeRuns -= 1
      if activeRuns == 0 {
        if isStarted {
          isStarted = false
          machine = ShutterMachine.State()
          lane.send(.stop)
        } else if case .available(.starting) = status {
          // Cancelled during the authorization prompt: no engine will report a stop.
          status = .available(.stopped)
        }
      }
    }
    if !isStarted {
      if backend.needsAuthorization {
        if case .available(.stopped) = status { status = .available(.starting) }
        let authorization = await CameraAuthorization.request()
        guard !Task.isCancelled else { return }
        guard case .authorized = authorization else {
          status = .accessDenied
          return
        }
      }
      if !isStarted {
        isStarted = true
        machine = ShutterMachine.State()
        status = .available(.starting)
        startEngineIfNeeded()
        lane.send(.start)
      }
    }
    await untilCancelled()
  }

  private func untilCancelled() async {
    while !Task.isCancelled {
      try? await Task.sleep(for: .seconds(3600))
    }
  }

  /// Picks the backend from the source once and drains the lane on the session queue for the
  /// camera's life. The engine holds the camera weakly; the lane's end (the camera's deinit) ends
  /// the drain.
  private func startEngineIfNeeded() {
    guard engineTask == nil else { return }
    let (events, sink) = AsyncStream<EngineEvent>.makeStream(bufferingPolicy: .unbounded)
    let engine: any CameraBackend =
      switch backend {
      case .hardware:
        CameraEngine(camera: self, configuration: configuration, intentBox: lane.intentBox, events: sink)
      case .simulated(let simulation):
        SimulatedEngine(simulation: simulation, camera: self, configuration: configuration, intentBox: lane.intentBox, events: sink)
      }
    let commands = lane.commands
    engineTask = Task { @CaptureActor in
      await engine.drain(commands)
      sink.finish()
    }
    Task { @MainActor [weak self] in
      for await event in events {
        self?.apply(event)
      }
    }
  }

  private func apply(_ event: EngineEvent) {
    switch event {
    case .status(let status):
      self.status = status
      // A press can't outlive the session it began in: nothing else ends it once the source
      // that holds it stops reporting.
      if case .available(.running) = status {} else { machine = ShutterMachine.State() }
    case .facts(let facts):
      self.facts = facts
    case .readings(let readings):
      apply(readings: readings)
    case .readiness(let phase):
      apply(readiness: phase)
    case .readinessTracker(let tracker):
      readinessTracker = tracker
    case .preview(let content):
      previewSource.content = content
    case .hardwareControls(let appearance):
      hardwareControlsAppearance = appearance
    case .failure(let failure):
      self.failure = failure
    case .subjectAreaChanged:
      if case .point = intent.focus {
        updateIntent { $0.focus = .continuous }
      }
    case .adopt(let adoption):
      adopt(adoption)
    }
  }

  func adopt(_ adoption: IntentAdoption) {
    switch adoption {
    case .lens(let id):
      if let lens = facts.lenses.first(where: { $0.id == id }) {
        self.lens = lens
      }
    case .lensSwitchFailed(let requested, let connected):
      guard intent.lensID == requested, let lens = facts.lenses.first(where: { $0.id == connected }) else { return }
      self.lens = lens
    case .exposure(let program):
      intent.exposure = program
      lane.adoptIntent { $0.exposure = program }
    case .whiteBalance(let whiteBalance):
      intent.whiteBalance = whiteBalance
      lane.adoptIntent { $0.whiteBalance = whiteBalance }
    case .focus(let focus):
      intent.focus = focus
      lane.adoptIntent { $0.focus = focus }
    case .zoom(let zoom):
      intent.zoom = zoom
      lane.adoptIntent { $0.zoom = zoom }
    case .bias(let bias):
      intent.bias = bias
      lane.adoptIntent { $0.bias = bias }
    }
  }

  func apply(readings: DeviceReadings) {
    self.readings = readings
  }

  func apply(readiness: ShutterState.Phase) {
    self.readiness = readiness
  }

  /// `willCapturePhotoFor`: the exposure happened.
  func photoWillCapture() {
    captureCount += 1
  }

  /// `didFinishCaptureFor`, the guaranteed last callback of a request.
  func photoDidFinish(_ result: Result<Photo, CameraFailure>) {
    photosInFlight = max(0, photosInFlight - 1)
    switch result {
    case .success(let photo):
      guard let deliver else { return }
      Task { @MainActor in await deliver(photo) }
    case .failure(let failure):
      self.failure = failure
    }
  }

  /// A tracked request that never reached the photo output.
  func captureCouldNotStart(uniqueID: Int64, message: String) {
    readinessTracker?.stopTracking(uniqueID: uniqueID)
    photoDidFinish(.failure(CameraFailure(kind: .photoCapture, message: message)))
  }
}

extension Camera {
  var respondsToHardwareButtons: Bool {
    switch shutter.phase {
    case .unavailable: false
    case .ready, .busy: true
    }
  }

  func receive(_ input: ShutterInput) {
    var machine = self.machine
    let effect = ShutterMachine.reduce(&machine, input, canPress: shutter.isEnabled)
    self.machine = machine
    guard case .capturePhoto? = effect else { return }
    capturePhoto()
  }

  /// Builds the settings and tracks the request on the main actor before any hop, so readiness
  /// flips synchronously and a queued touch can't fire a second capture.
  private func capturePhoto() {
    guard let connected = facts.connected, let readinessTracker else { return }
    let shot = PhotoShot(
      format: connected.photo.format,
      flash: flash,
      resolution: photoResolution,
      dimensions: photoResolution.resolve(in: connected.photo.resolutions),
      isMirrored: lens?.position == .front && configuration.mirroring == .matchesPreview,
      exposure: intent.exposure
    )
    // The facts describe the connected camera. While a lens switch is queued, or done with its
    // facts still on their way here, the tracked settings carry only what every camera accepts.
    let tracked = shot.forTracking(lensSwitchPending: lens?.id != connected.lensID)
    let settings = PhotoSettingsBuilder.settings(for: tracked, options: configuration.photo, output: connected.photo.output)
    configuration.photo.customizeSettings?(settings)
    let request = PhotoRequest(settings: settings, shot: shot)
    readinessTracker.startTracking(request)
    photosInFlight += 1
    lane.send(.capturePhoto(request))
  }
}
