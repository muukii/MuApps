import Foundation

/// The camera with no hardware. Lenses come from the simulation, readings converge on the intent
/// on a timer, readiness advances on timers, and each press delivers a photo rendered from the
/// test pattern. A DNG is impossible here, so ProRAW options deliver their fallback format.
@CaptureActor
final class SimulatedEngine: CameraBackend {
  private let simulation: CameraSimulation
  private let configuration: EngineConfiguration
  private let intentBox: IntentBox
  private let events: AsyncStream<EngineEvent>.Continuation
  private weak var camera: Camera?

  private var lenses: [CameraLens] = []
  private var connected: (lens: CameraLens, device: ConnectedDevice)?
  private var applied: DeviceIntent?
  private var readings = DeviceReadings()
  private var readingsLoop: Task<Void, Never>?
  private var subjectAreaTimer: Task<Void, Never>?
  private var isRunning = false
  private var photosInFlight = 0
  private var stopWaiters: [CheckedContinuation<Void, Never>] = []

  nonisolated init(
    simulation: CameraSimulation,
    camera: Camera,
    configuration: EngineConfiguration,
    intentBox: IntentBox,
    events: AsyncStream<EngineEvent>.Continuation
  ) {
    self.simulation = simulation
    self.camera = camera
    self.configuration = configuration
    self.intentBox = intentBox
    self.events = events
  }

  func drain(_ commands: AsyncStream<LaneCommand>) async {
    for await command in commands {
      switch command {
      case .start: start()
      case .stop: await stop()
      case .reconcile: reconcile(full: false)
      case .capturePhoto(let request): capture(request)
      }
    }
    readingsLoop?.cancel()
    subjectAreaTimer?.cancel()
  }

  private func start() {
    if lenses.isEmpty {
      lenses = SimulatedDevice.lenses(for: simulation, selection: configuration.lensSelection)
      CapturedFileStore.sweepOrphans()
    }
    guard !lenses.isEmpty else {
      events.yield(.status(.unavailable(.noCamera)))
      return
    }
    if let camera {
      events.yield(.readinessTracker(SimulatedReadinessTracker(camera: camera)))
    }
    events.yield(.preview(.testPattern))
    isRunning = true
    reconcile(full: true)
    events.yield(.status(.available(.running)))
    events.yield(.readiness(.ready))
    startReadingsLoop()
  }

  /// Nothing to stop after a failed start, whose status stays `.unavailable`.
  private func stop() async {
    guard isRunning else { return }
    while photosInFlight > 0 {
      await withCheckedContinuation { stopWaiters.append($0) }
    }
    isRunning = false
    readingsLoop?.cancel()
    readingsLoop = nil
    subjectAreaTimer?.cancel()
    events.yield(.readiness(.unavailable))
    events.yield(.status(.available(.stopped)))
  }

  private func reconcile(full: Bool) {
    guard isRunning else { return }
    let intent = intentBox.value
    guard let lens = LensResolution.lens(for: intent, in: lenses) else { return }
    let lensChanged = lens.id != connected?.lens.id
    let aspects = intent.aspects(toReconcileFrom: applied, lensChanged: lensChanged, full: full)
    if lensChanged {
      connected = (lens, SimulatedDevice.connectedDevice(for: lens, options: configuration.photo))
      publishFacts()
    }
    if aspects.contains(.focus) {
      scheduleSubjectAreaChange(for: intent.focus)
    }
    applied = intent
  }

  private func publishFacts() {
    events.yield(
      .facts(
        DeviceFacts(
          positions: LensResolution.positions(of: lenses),
          lenses: lenses,
          defaultLensID: nil,
          connected: connected?.device
        )))
  }

  /// A tapped subject "moves" after a while, the way a real scene change ends a focus tap.
  private func scheduleSubjectAreaChange(for focus: DeviceIntent.Focus) {
    subjectAreaTimer?.cancel()
    guard case .point = focus else { return }
    subjectAreaTimer = Task { @CaptureActor [events] in
      try? await Task.sleep(for: .seconds(2.5))
      guard !Task.isCancelled else { return }
      events.yield(.subjectAreaChanged)
    }
  }

  private func startReadingsLoop() {
    readingsLoop?.cancel()
    readingsLoop = Task { @CaptureActor [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(50))
        guard !Task.isCancelled, let self else { return }
        self.stepReadings()
      }
    }
  }

  private func stepReadings() {
    guard let connected else { return }
    let targets = SimulatedDevice.targets(for: intentBox.value, lens: connected.lens, ranges: connected.device.ranges)
    let next = SimulatedDevice.step(readings, toward: targets)
    guard next != readings else { return }
    readings = next
    events.yield(.readings(next))
  }

  private func capture(_ request: PhotoRequest) {
    guard isRunning, let camera, let connected else {
      Task { @MainActor [camera] in
        camera?.captureCouldNotStart(uniqueID: request.uniqueID, message: "The camera is not running.")
      }
      return
    }
    photosInFlight += 1
    let phase = TestPattern.phase()
    let delay = simulation.processingDelay
    let options = configuration.photo
    // Like the hardware engine: a lens switch queued ahead of the press decides the photo's size.
    let photo = connected.device.photo
    let shot = request.shot.resolved(flashModes: photo.output.flashModes, offered: photo.resolutions, ceiling: photo.output.maxDimensions)
    Task { @CaptureActor [weak self, events] in
      try? await Task.sleep(for: .milliseconds(80))
      await camera.photoWillCapture()
      events.yield(.readiness(.busy(.processing)))
      try? await Task.sleep(for: delay)
      let result = SimulatedPhoto.make(shot: shot, options: options, phase: phase)
      self?.captureDidFinish()
      await camera.photoDidFinish(result)
    }
  }

  private func captureDidFinish() {
    photosInFlight -= 1
    if photosInFlight == 0 {
      events.yield(.readiness(isRunning ? .ready : .unavailable))
      let waiters = stopWaiters
      stopWaiters = []
      for waiter in waiters {
        waiter.resume()
      }
    }
  }
}

/// Readiness for the simulated camera: a press shows the shutter busy at once; the engine's
/// timers bring it back.
@MainActor
final class SimulatedReadinessTracker: ReadinessTracking {
  private weak var camera: Camera?

  nonisolated init(camera: Camera) {
    self.camera = camera
  }

  func startTracking(_ request: PhotoRequest) {
    camera?.apply(readiness: .busy(.waitingForCapture))
  }

  func stopTracking(uniqueID: Int64) {
    camera?.apply(readiness: .ready)
  }
}
