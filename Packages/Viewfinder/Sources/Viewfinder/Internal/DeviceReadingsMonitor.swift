import AVFoundation
import Synchronization

/// Watches a device's live values through KVO, which fires on AVFoundation's threads, and hands
/// the main actor at most one update per turn however many keys change in between.
final class DeviceReadingsMonitor {
  private let coalescer: ReadingsCoalescer
  private var observations: [NSKeyValueObservation] = []

  init(
    device: AVCaptureDevice,
    publish: @escaping @Sendable (DeviceReadings) -> Void,
    exposureOffsetDidChange: @escaping @Sendable (Float) -> Void
  ) {
    coalescer = ReadingsCoalescer(publish: publish, exposureOffsetDidChange: exposureOffsetDidChange)
    let coalescer = coalescer
    observations = [
      device.observe(\.isAdjustingExposure, options: [.initial, .new]) { _, change in
        coalescer.update { $0.isAdjustingExposure = change.newValue ?? false }
      },
      device.observe(\.isAdjustingFocus, options: [.initial, .new]) { _, change in
        coalescer.update { $0.isAdjustingFocus = change.newValue ?? false }
      },
      device.observe(\.isAdjustingWhiteBalance, options: [.initial, .new]) { _, change in
        coalescer.update { $0.isAdjustingWhiteBalance = change.newValue ?? false }
      },
    ]
    #if os(iOS)
    observations += [
      device.observe(\.iso, options: [.initial, .new]) { _, change in
        coalescer.update { $0.iso = change.newValue.map { ISO(Double($0)) } }
      },
      // Struct-typed values arrive as NSValue, which `observe` cannot unbox, so they are read off
      // the device instead.
      device.observe(\.exposureDuration, options: [.initial, .new]) { device, _ in
        let seconds = device.exposureDuration.seconds
        coalescer.update { $0.shutterSpeed = seconds.isFinite && seconds > 0 ? ShutterSpeed(seconds) : nil }
      },
      device.observe(\.exposureTargetBias, options: [.initial, .new]) { _, change in
        coalescer.update { $0.bias = change.newValue.map { ExposureBias(Double($0)) } }
      },
      device.observe(\.exposureTargetOffset, options: [.initial, .new]) { _, change in
        guard let offset = change.newValue else { return }
        coalescer.update { $0.exposureOffset = Double(offset) }
        coalescer.exposureOffsetChanged(offset)
      },
      device.observe(\.deviceWhiteBalanceGains, options: [.initial, .new]) { device, _ in
        let gains = device.deviceWhiteBalanceGains
        guard gains.redGain > 0, gains.greenGain > 0, gains.blueGain > 0 else { return }
        let values = device.temperatureAndTintValues(for: gains)
        coalescer.update {
          $0.temperature = Kelvin(Double(values.temperature))
          $0.tint = Tint(Double(values.tint))
        }
      },
      device.observe(\.lensPosition, options: [.initial, .new]) { _, change in
        coalescer.update { $0.lensPosition = change.newValue.map { LensPosition(Double($0)) } }
      },
      device.observe(\.videoZoomFactor, options: [.initial, .new]) { _, change in
        coalescer.update { $0.videoZoomFactor = change.newValue.map(Double.init) }
      },
      device.observe(\.isRampingVideoZoom, options: [.initial, .new]) { _, change in
        coalescer.update { $0.isRampingZoom = change.newValue ?? false }
      },
    ]
    #endif
  }

  func stop() {
    observations = []
  }
}

/// The latest readings under a lock, with one pending hop per destination at a time.
final class ReadingsCoalescer: Sendable {
  private struct State {
    var readings = DeviceReadings()
    var isPublishScheduled = false
    var pendingOffset: Float?
  }

  private let state = Mutex(State())
  private let publish: @Sendable (DeviceReadings) -> Void
  private let exposureOffsetDidChange: @Sendable (Float) -> Void

  init(publish: @escaping @Sendable (DeviceReadings) -> Void, exposureOffsetDidChange: @escaping @Sendable (Float) -> Void) {
    self.publish = publish
    self.exposureOffsetDidChange = exposureOffsetDidChange
  }

  func update(_ change: (inout DeviceReadings) -> Void) {
    let shouldSchedule = state.withLock { state in
      change(&state.readings)
      defer { state.isPublishScheduled = true }
      return !state.isPublishScheduled
    }
    guard shouldSchedule else { return }
    Task { @MainActor [self] in
      let readings = state.withLock { state in
        state.isPublishScheduled = false
        return state.readings
      }
      publish(readings)
    }
  }

  func exposureOffsetChanged(_ offset: Float) {
    let shouldSchedule = state.withLock { state in
      defer { state.pendingOffset = offset }
      return state.pendingOffset == nil
    }
    guard shouldSchedule else { return }
    Task { [self] in
      let offset = state.withLock { state in
        defer { state.pendingOffset = nil }
        return state.pendingOffset
      }
      if let offset {
        exposureOffsetDidChange(offset)
      }
    }
  }
}
