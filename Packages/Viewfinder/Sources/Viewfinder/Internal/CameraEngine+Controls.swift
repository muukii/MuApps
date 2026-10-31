import AVFoundation

/// The sliders Camera Control drives, so a changed intent can be written back to them.
struct HardwareSliders {
  var iso: AVCaptureSlider?
  var shutterSpeed: AVCaptureSlider?
  var whiteBalance: AVCaptureSlider?
  var focus: AVCaptureSlider?
  var lensPicker: AVCaptureIndexPicker?
  var lensesInPicker: [CameraLens] = []
}

extension CameraEngine {
  /// Builds the `HardwareControl` entries for the connected device, when the hardware has Camera
  /// Control. System sliders write the device themselves and report on the main actor; the
  /// library's sliders act on the session queue, write the device there, and hand the camera the
  /// value as intent.
  func installControls(on connection: DeviceConnection, rig: Rig) {
    #if os(iOS)
    let session = rig.session
    guard session.supportsControls, !configuration.hardwareControls.isEmpty else { return }
    if session.controlsDelegate == nil {
      rig.controlsDelegate = ControlsDelegate(events: events)
      session.setControlsDelegate(rig.controlsDelegate, queue: CaptureActor.shared.queue)
    }
    let device = connection.device
    let lens = connection.lens
    let facts = DeviceDiscovery.connectedDevice(lens: lens, device: device, photoOutput: rig.photoOutput, options: configuration.photo, resolutions: resolutions(of: device))
    let queue = CaptureActor.shared.queue
    var sliders = HardwareSliders()
    var controls: [AVCaptureControl] = []

    for entry in configuration.hardwareControls.prefix(session.maxControlsCount) {
      let control: AVCaptureControl
      switch entry {
      case .zoom:
        guard facts.support.zoom else { continue }
        control = AVCaptureSystemZoomSlider(device: device) { [weak camera] factor in
          camera?.zoom.value = ZoomFactor(ZoomMapping.displayZoom(videoZoomFactor: Double(factor), lens: lens))
        }
      case .exposureBias:
        guard facts.support.exposureBias else { continue }
        control = AVCaptureSystemExposureBiasSlider(device: device) { [weak camera] bias in
          camera?.exposure.bias.value = ExposureBias(Double(bias))
        }
      case .lensPicker:
        let lenses = rig.facts.lenses.filter { $0.position == lens.position }
        guard lenses.count > 1 else { continue }
        let picker = AVCaptureIndexPicker("Lens", symbolName: "camera.aperture", localizedIndexTitles: lenses.map(\.label))
        picker.selectedIndex = lenses.firstIndex { $0.id == lens.id } ?? 0
        picker.setActionQueue(queue) { [events] index in
          guard lenses.indices.contains(index) else { return }
          events.yield(.adopt(.lens(lenses[index].id)))
        }
        sliders.lensPicker = picker
        sliders.lensesInPicker = lenses
        control = picker
      case .iso:
        guard facts.support.customExposure else { continue }
        let slider = AVCaptureSlider("ISO", symbolName: "camera.aperture", values: ISO.stops(in: facts.ranges.iso).map { Float($0.rawValue) })
        slider.setActionQueue(queue) { [weak self] value in
          Task { @CaptureActor in self?.hardwareControlDidSet(iso: ISO(Double(value))) }
        }
        sliders.iso = slider
        control = slider
      case .shutterSpeed:
        guard facts.support.customExposure else { continue }
        let slider = AVCaptureSlider("Shutter", symbolName: "camera.shutter.button", values: ShutterSpeed.stops(in: facts.ranges.shutterSpeed).map { Float($0.rawValue) })
        slider.setActionQueue(queue) { [weak self] value in
          Task { @CaptureActor in self?.hardwareControlDidSet(shutterSpeed: ShutterSpeed(Double(value))) }
        }
        sliders.shutterSpeed = slider
        control = slider
      case .whiteBalance:
        guard facts.support.whiteBalanceLock else { continue }
        let slider = AVCaptureSlider("White Balance", symbolName: "thermometer.medium", values: Kelvin.stops(in: facts.ranges.temperature).map { Float($0.rawValue) })
        slider.localizedValueFormat = "%@K"
        slider.setActionQueue(queue) { [weak self] value in
          Task { @CaptureActor in self?.hardwareControlDidSet(temperature: Kelvin(Double(value))) }
        }
        sliders.whiteBalance = slider
        control = slider
      case .focus:
        guard facts.support.lensPositionLock else { continue }
        let slider = AVCaptureSlider("Focus", symbolName: "scope", in: Float(0)...Float(1))
        slider.setActionQueue(queue) { [weak self] value in
          Task { @CaptureActor in self?.hardwareControlDidSet(lensPosition: LensPosition(Double(value))) }
        }
        sliders.focus = slider
        control = slider
      }
      guard session.canAddControl(control) else { continue }
      session.addControl(control)
      controls.append(control)
    }
    connection.controls = controls
    connection.controlSliders = sliders
    #endif
  }

  func removeControls(_ connection: DeviceConnection, from session: AVCaptureSession) {
    #if os(iOS)
    for control in connection.controls {
      session.removeControl(control)
    }
    connection.controls = []
    connection.controlSliders = HardwareSliders()
    #endif
  }

  /// Writes an intent change back to the sliders. Slider values must change on their action
  /// queue, which is this actor's queue.
  func syncControls(with intent: DeviceIntent, connection: DeviceConnection) {
    #if os(iOS)
    let sliders = connection.controlSliders
    if let slider = sliders.iso, let iso = intent.exposure.isoTarget {
      slider.setValueIfChanged(Float(iso.rawValue))
    }
    if let slider = sliders.shutterSpeed, let speed = intent.exposure.shutterSpeedTarget {
      slider.setValueIfChanged(Float(speed.rawValue))
    }
    if let slider = sliders.whiteBalance, case .locked(let temperature, _) = intent.whiteBalance {
      slider.setValueIfChanged(Float(temperature.rawValue))
    }
    if let slider = sliders.focus, case .locked(let position) = intent.focus {
      slider.setValueIfChanged(Float(position.rawValue))
    }
    if let picker = sliders.lensPicker, let index = sliders.lensesInPicker.firstIndex(where: { $0.id == connection.lens.id }), picker.selectedIndex != index {
      picker.selectedIndex = index
    }
    #endif
  }

  #if os(iOS)
  /// A library slider moved: the device takes the value now, and the camera adopts it as intent
  /// without a reconcile, since the engine already applied it.
  private func hardwareControlDidSet(iso: ISO) {
    adoptExposure(intent.exposure.fixing(iso: iso))
  }

  private func hardwareControlDidSet(shutterSpeed: ShutterSpeed) {
    adoptExposure(intent.exposure.fixing(shutterSpeed: shutterSpeed))
  }

  private func adoptExposure(_ program: ExposureProgram) {
    var next = intent
    next.exposure = program
    applyAdopted(next)
    events.yield(.adopt(.exposure(program)))
  }

  private func hardwareControlDidSet(temperature: Kelvin) {
    var next = intent
    let tint: Tint = if case .locked(_, let tint) = next.whiteBalance { tint } else { Tint(0) }
    next.whiteBalance = .locked(temperature, tint)
    applyAdopted(next)
    events.yield(.adopt(.whiteBalance(next.whiteBalance)))
  }

  private func hardwareControlDidSet(lensPosition: LensPosition) {
    var next = intent
    next.focus = .locked(lensPosition)
    applyAdopted(next)
    events.yield(.adopt(.focus(next.focus)))
  }

  /// Applies `next` as if the lane had delivered it, so `applied` already holds the value when
  /// the camera's adopted intent arrives and no second write follows.
  private func applyAdopted(_ next: DeviceIntent) {
    reconcile(next, full: false)
  }
  #endif
}

#if os(iOS)
/// Camera Control's appearance, from the session queue to the camera.
final class ControlsDelegate: NSObject, AVCaptureSessionControlsDelegate {
  private let events: AsyncStream<EngineEvent>.Continuation

  init(events: AsyncStream<EngineEvent>.Continuation) {
    self.events = events
  }

  func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {
    events.yield(.hardwareControls(.active))
  }

  func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {
    events.yield(.hardwareControls(.fullscreen))
  }

  func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {
    events.yield(.hardwareControls(.active))
  }

  func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {
    events.yield(.hardwareControls(.inactive))
  }
}

extension AVCaptureSlider {
  fileprivate func setValueIfChanged(_ value: Float) {
    if abs(self.value - value) > 0.0001 {
      self.value = value
    }
  }
}
#endif
