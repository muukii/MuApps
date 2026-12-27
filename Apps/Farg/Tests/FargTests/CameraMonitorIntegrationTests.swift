#if targetEnvironment(simulator)
  import AVFoundation
  import Camera
  import CoreImage
  import MetalKit
  import SwiftUI
  import Testing

  @testable import Farg

  /// Exercises the real preview reader, Metal surface and movie writer together.
  /// Only the camera hardware is replaced with the package's moving color bars.
  @MainActor
  struct CameraMonitorIntegrationTests {
    @Test
    func monitoringAConstantLookKeepsTheRecordedColorBars() async throws {
      let fixture = LUTLibraryTestFixture()
      defer { fixture.removeFiles() }
      try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
      let url = fixture.directory.appendingPathComponent("Black.cube")
      let cube = "LUT_3D_SIZE 2\n" + String(repeating: "0 0 0\n", count: 8)
      try cube.write(to: url, atomically: true, encoding: .utf8)
      let lut = try fixture.library.importLUT(from: url, into: .look)
      let monitor = try CameraMonitor(profile: .standard, lookID: lut.id, library: fixture.library)

      var proxy: VideoCameraProxy?
      var movie: Video?
      let preview = VideoCamera { camera in
        if camera.status == .available(.running) {
          CameraMonitorView(camera: camera, monitor: monitor) { error in
            Issue.record(error)
          }
          .onAppear { proxy = camera }
        }
      }
      .onVideoCapture { movie = $0 }
      .onFailure { Issue.record("Camera failed: \($0)") }
      .cameraSource(.simulated(.init()))
      let scene = try #require(
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
      )
      let window = UIWindow(windowScene: scene)
      window.rootViewController = UIHostingController(rootView: preview)
      window.makeKeyAndVisible()
      defer {
        window.isHidden = true
        window.rootViewController = nil
      }

      func hasPresentedFrame(_ view: UIView) -> Bool {
        if let display = view as? CameraMonitorView.Display {
          return (display.layer as? CAMetalLayer)?.colorspace?.name == CGColorSpace.coreMedia709
        }
        return view.subviews.contains { hasPresentedFrame($0) }
      }

      for _ in 0..<250 {
        if hasPresentedFrame(window) { break }
        try await Task.sleep(for: .milliseconds(20))
      }
      try #require(hasPresentedFrame(window))
      let camera = try #require(proxy)
      camera.startRecording()
      try await Task.sleep(for: .seconds(1))
      camera.stopRecording()
      for _ in 0..<250 {
        if movie != nil { break }
        try await Task.sleep(for: .milliseconds(20))
      }

      let recorded = try #require(movie)
      defer { withExtendedLifetime(recorded) {} }
      let generator = AVAssetImageGenerator(asset: AVURLAsset(url: recorded.file.url))
      let (image, _) = try await generator.image(at: .zero)
      let source = CIImage(cgImage: image)
      var bytes = [UInt8](repeating: 0, count: 4)
      bytes.withUnsafeMutableBytes { storage in
        FargCIContext.shared.render(
          source, toBitmap: storage.baseAddress!, rowBytes: 4,
          bounds: CGRect(x: 10, y: image.height / 2, width: 1, height: 1),
          format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        )
      }
      // The first color bar is light gray even with the black monitoring LUT.
      #expect(bytes.prefix(3).allSatisfy { $0 > 120 })
    }
  }
#endif
