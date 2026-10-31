import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import Viewfinder

/// The simulated backend through the public API, run the way a `.camera` scope runs it.
@MainActor
struct SimulatedCameraTests {
  @MainActor
  private final class Deliveries {
    var photos: [Photo] = []
  }

  private func waitUntil(_ what: String, timeout: Duration = .seconds(5), _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
      guard ContinuousClock.now < deadline else {
        throw TimeoutError(what: what)
      }
      try await Task.sleep(for: .milliseconds(10))
    }
  }

  private struct TimeoutError: Error, CustomStringConvertible {
    let what: String
    var description: String { "timed out waiting for \(what)" }
  }

  private func isRunning(_ camera: Camera) -> Bool {
    if case .available(.running) = camera.status { true } else { false }
  }

  @Test func runsDiscoversAndReflectsIntents() async throws {
    let camera = Camera(
      photo: .appleProRAW(fallback: .heif),
      lenses: .physical(includingCrops: true),
      source: .simulated(CameraSimulation(processingDelay: .milliseconds(30)))
    )
    guard case .available(.stopped) = camera.status else {
      Issue.record("a fresh camera is stopped, not \(camera.status)")
      return
    }
    #expect(camera.lenses.isEmpty)
    #expect(!camera.shutter.isEnabled)

    let run = Task { await camera.run() }
    defer { run.cancel() }
    try await waitUntil("running") { isRunning(camera) }
    try await waitUntil("readiness") { camera.shutter.isEnabled }

    #expect(camera.availablePositions == [.back, .front])
    #expect(camera.lenses.map(\.label) == ["0.5×", "1×", "2×", "5×"])
    #expect(camera.lens?.label == "1×")
    #expect(camera.canFlip)
    #expect(camera.photo.format == .heif)
    #expect(camera.photo.resolutions == [PhotoResolution(width: 4032, height: 3024), PhotoResolution(width: 8064, height: 6048)])
    #expect(camera.exposure.program == .automatic)
    #expect(camera.exposure.iso.isAdjustable)
    #expect(camera.zoom.value == ZoomFactor(1))

    camera.exposure.iso.value = ISO(400)
    #expect(camera.exposure.program == .isoPriority(ISO(400)))
    #expect(camera.exposure.iso.value == ISO(400))
    try await waitUntil("the ISO reading") { camera.exposure.iso.reading == ISO(400) && !camera.exposure.iso.isAdjusting }

    camera.exposure.shutterSpeed.value = ShutterSpeed(1 / 250)
    #expect(camera.exposure.program == .manual(ShutterSpeed(1 / 250), ISO(400)))
    #expect(camera.exposure.bias.availability == .metering)

    camera.whiteBalance.temperature.value = Kelvin(4000)
    #expect(!camera.whiteBalance.isAutomatic)
    try await waitUntil("the temperature reading") { camera.whiteBalance.temperature.reading == Kelvin(4000) }

    camera.zoom.value = ZoomFactor(3)
    try await waitUntil("the zoom reading") { camera.zoom.reading == ZoomFactor(3) }

    camera.focusPoint = DevicePoint(x: 0.2, y: 0.8)
    #expect(camera.focusPoint == DevicePoint(x: 0.2, y: 0.8))
    #expect(camera.focus.isAutomatic)
    camera.focus.value = LensPosition(0.25)
    #expect(camera.focusPoint == nil)
    #expect(!camera.focus.isAutomatic)
    try await waitUntil("the lens position reading") { camera.focus.reading == LensPosition(0.25) }

    camera.lens = camera.lenses[3]
    #expect(camera.lens?.label == "5×")
    #expect(camera.zoom.value == ZoomFactor(5))
    try await waitUntil("the telephoto facts") { camera.photo.resolutions == [PhotoResolution(width: 4032, height: 3024)] }

    camera.position.flip()
    #expect(camera.position == .front)
    #expect(camera.lenses.map(\.label) == ["1×"])
    try await waitUntil("the front facts") { camera.photo.resolutions.count == 1 && camera.lens?.position == .front }
  }

  @Test func aPressDeliversAPhotoWhoseFileLivesWithTheToken() async throws {
    let camera = Camera(
      photo: .jpeg(quality: 0.8),
      source: .simulated(CameraSimulation(processingDelay: .milliseconds(30)))
    )
    let deliveries = Deliveries()
    camera.deliver = { photo in deliveries.photos.append(photo) }
    let run = Task { await camera.run() }
    try await waitUntil("readiness") { camera.shutter.isEnabled }
    #expect(camera.photo.resolution == .full)
    camera.photo.resolution = .standard

    camera.activateShutter()
    #expect(!camera.shutter.isEnabled)
    #expect(camera.shutter.photosInFlight == 1)
    try await waitUntil("a delivered photo") { !deliveries.photos.isEmpty }

    let url: URL = try {
      let photo = deliveries.photos.removeFirst()
      #expect(photo.format == .jpeg)
      #expect(photo.pixelSize == CGSize(width: 3024, height: 4032))
      #expect(photo.preview?.width == 384)
      #expect(photo.preview?.height == 512)
      let source = try #require(CGImageSourceCreateWithURL(photo.file.url as CFURL, nil))
      let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
      #expect(properties[kCGImagePropertyPixelWidth] as? Int == 4032)
      #expect(properties[kCGImagePropertyPixelHeight] as? Int == 3024)
      #expect(properties[kCGImagePropertyOrientation] as? UInt32 == CGImagePropertyOrientation.right.rawValue)
      #expect(try photo.data().count > 0)
      return photo.file.url
    }()
    try await waitUntil("the token's file to be deleted") { !FileManager.default.fileExists(atPath: url.path) }

    try await waitUntil("the shutter to settle") { camera.shutter.isIdle && camera.shutter.isEnabled }
    #expect(camera.shutter.captureCount == 1)

    run.cancel()
    try await waitUntil("stopped") {
      if case .available(.stopped) = camera.status { true } else { false }
    }
    #expect(!camera.shutter.isEnabled)
  }

  /// The press builds its request from the facts of the lens it sees; the lane carries the lens
  /// switch ahead of the press, and the photo is taken on the lens the person chose.
  @Test func aPressRightAfterALensSwitchTakesThePhotoOnTheNewLens() async throws {
    let camera = Camera(
      photo: .jpeg(quality: 0.8),
      lenses: .physical(includingCrops: true),
      source: .simulated(CameraSimulation(processingDelay: .milliseconds(30)))
    )
    let deliveries = Deliveries()
    camera.deliver = { photo in deliveries.photos.append(photo) }
    let run = Task { await camera.run() }
    defer { run.cancel() }
    try await waitUntil("readiness") { camera.shutter.isEnabled }
    #expect(camera.photo.resolution(for: .full) == PhotoResolution(width: 8064, height: 6048))

    camera.lens = camera.lenses[3]
    camera.activateShutter()
    try await waitUntil("a delivered photo") { !deliveries.photos.isEmpty }
    #expect(deliveries.photos.first?.pixelSize == CGSize(width: 3024, height: 4032))
  }

  /// The engine reports which lens the connection kept; the camera follows it unless the person
  /// has already chosen another lens meanwhile.
  @Test func aFailedLensSwitchRevertsToTheConnectedLensUnlessTheChoiceMovedOn() async throws {
    let camera = Camera(lenses: .physical(includingCrops: true), source: .simulated(CameraSimulation()))
    let run = Task { await camera.run() }
    defer { run.cancel() }
    try await waitUntil("running") { isRunning(camera) }
    let (main, telephoto, ultraWide) = (camera.lenses[1], camera.lenses[3], camera.lenses[0])

    camera.lens = telephoto
    camera.adopt(.lensSwitchFailed(requested: telephoto.id, connected: main.id))
    #expect(camera.lens == main)

    camera.lens = telephoto
    camera.lens = ultraWide
    camera.adopt(.lensSwitchFailed(requested: telephoto.id, connected: main.id))
    #expect(camera.lens == ultraWide)
  }

  /// A hardware press whose release never arrives (the scope left mid-press) must not own the
  /// shutter into the next run.
  @Test func aPressDoesNotOutliveTheSessionItBeganIn() async throws {
    let camera = Camera(source: .simulated(CameraSimulation(processingDelay: .milliseconds(30))))
    var run = Task { await camera.run() }
    try await waitUntil("readiness") { camera.shutter.isEnabled }
    camera.receive(.press(.hardware))
    #expect(camera.shutter.isPressed)

    run.cancel()
    try await waitUntil("stopped") { camera.status == .available(.stopped) }
    #expect(!camera.shutter.isPressed)

    run = Task { await camera.run() }
    defer { run.cancel() }
    try await waitUntil("readiness") { camera.shutter.isEnabled }
    camera.activateShutter()
    #expect(camera.shutter.photosInFlight == 1)
  }

  @Test func aRunCancelledWhileStartingEndsStopped() async throws {
    let camera = Camera(source: .simulated(CameraSimulation()))
    let run = Task { await camera.run() }
    run.cancel()
    try await waitUntil("stopped") { camera.status == .available(.stopped) }
    try await Task.sleep(for: .milliseconds(50))
    #expect(camera.status == .available(.stopped))
    #expect(!camera.shutter.isEnabled)
  }

  @Test func aPreviewOnlyScopeNeverCaptures() async throws {
    let camera = Camera(source: .simulated(CameraSimulation()))
    camera.allowsCapture = false
    let run = Task { await camera.run() }
    defer { run.cancel() }
    try await waitUntil("running") { isRunning(camera) }
    try await Task.sleep(for: .milliseconds(50))
    #expect(!camera.shutter.isEnabled)
    camera.activateShutter()
    #expect(camera.shutter.photosInFlight == 0)
    camera.allowsCapture = true
    #expect(camera.shutter.isEnabled)
  }
}
