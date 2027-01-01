#if targetEnvironment(simulator)
  import AVFoundation
  import Camera
  import CoreImage
  import MetalKit
  import SwiftUI
  import Testing

  @testable import Farg
  @testable import FargCamera
  @testable import FargMedia

  /// Exercises the real preview reader, Metal surface and movie writer together.
  /// Simulated color bars stand in for hardware. Inspect assets at the Photos boundary.
  @MainActor
  struct CameraMonitorIntegrationTests {
    @Test
    func cameraSavesTheOriginalAndBakesTheLookIntoAMovieAndPhoto() async throws {
      let fixture = LUTLibraryTestFixture()
      defer { fixture.removeFiles() }
      try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
      let url = fixture.directory.appendingPathComponent("Black.cube")
      let cube = "LUT_3D_SIZE 2\n" + String(repeating: "0 0 0\n", count: 8)
      try cube.write(to: url, atomically: true, encoding: .utf8)
      let lut = try fixture.library.importLUT(from: url, into: .look)
      let suite = UUID().uuidString
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      var savedImages: [CGImage] = []
      var savedMovies: [URL] = []
      let model = CameraCaptureModel(
        defaults: defaults,
        saveVideo: { url in
          let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
          let (image, _) = try await generator.image(at: .zero)
          savedImages.append(image)
          savedMovies.append(url)
        },
        savePhoto: { data in
          savedImages.append(try #require(UIImage(data: data)?.cgImage))
        }
      )
      #expect(model.monitor?.movieRecipe == nil)
      model.selectPreview(.rec709, profile: .standard, library: fixture.library)
      #expect(model.monitor?.movieRecipe == nil)
      model.selectPreview(.look(lut.id), profile: .standard, library: fixture.library)
      let monitor = try #require(model.monitor)
      let recipe = try #require(monitor.movieRecipe)

      var proxy: VideoCameraProxy?
      var movie: Video?
      let preview = VideoCamera { camera in
        if camera.status == .available(.running) {
          CameraMonitorView(camera: camera, monitor: monitor) { error in
            Issue.record(error)
          }
          .background { CameraPhotoReader(camera: camera, model: model) }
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

      try await waitUntil { hasPresentedFrame(window) }
      let camera = try #require(proxy)
      model.takePhoto(profile: camera.profile)
      model.takePhoto(profile: camera.profile)
      try await waitUntil { !model.isTakingPhoto }
      try #require(model.alertMessage == nil)
      #expect(model.savedPhotoCount == 1)
      #expect(model.recordingCount == 0)
      #expect(savedMovies.isEmpty)
      let photo = try #require(savedImages.first)
      #expect(firstBar(photo).allSatisfy { $0 < 10 })

      camera.startRecording()
      try await Task.sleep(for: .seconds(1))
      camera.stopRecording()
      try await waitUntil { movie != nil }

      let recorded = try #require(movie)
      // Delivery may be queued behind another clip while the user changes Looks.
      model.selectPreview(.original, profile: .standard, library: fixture.library)
      await model.keep(recorded, movieRecipe: recipe)
      try await waitUntil { model.pendingLookCount == 0 }
      try #require(model.alertMessage == nil)
      #expect(model.recordingCount == 1)
      #expect(model.unsavedMovieCount == 0)
      #expect(model.latestThumbnail != nil)
      try #require(savedMovies.count == 2)
      #expect(savedMovies[0] == recorded.file.url)
      #expect(savedMovies[1] != recorded.file.url)
      #expect(!FileManager.default.fileExists(atPath: savedMovies[1].path))
      try #require(savedImages.count == 3)
      let original = savedImages[1]
      let baked = savedImages[2]
      #expect(firstBar(original).allSatisfy { $0 > 120 })
      #expect(firstBar(baked).allSatisfy { $0 < 10 })
      #expect(baked.width == original.width && baked.height == original.height)
      #expect(photo.width == original.width && photo.height == original.height)

      // A failure on the second import must leave the first movie editable.
      var imports: [URL] = []
      let failing = CameraCaptureModel(defaults: defaults, saveVideo: { url in
        imports.append(url)
        if imports.count == 2 { throw CocoaError(.fileWriteOutOfSpace) }
      })
      var failure: String?
      var clips: [VideoClip] = []
      failing.onSaveFailureAfterDismissal = { failure = $0 }
      await failing.keep(recorded, movieRecipe: recipe) { video, colorInfo in
        let clip = await VideoClip.cameraRecording(video, colorInfo: colorInfo)
        clips.append(clip)
      }
      try await waitUntil { failing.pendingLookCount == 0 }
      #expect(failure != nil)
      #expect(failing.recordingCount == 1)
      #expect(failing.unsavedMovieCount == 0)
      try #require(clips.count == 1)
      #expect(clips[0].lutInputColorSpace == recorded.profile.videoInputColorSpace)
      guard case .cameraRecording(let originalURL) = clips[0].content?.source.origin else {
        Issue.record("Expected a camera original in the editor batch.")
        return
      }
      #expect(originalURL == recorded.file.url)
      try #require(imports.count == 2)
      #expect(FileManager.default.fileExists(atPath: imports[0].path))
      #expect(!FileManager.default.fileExists(atPath: imports[1].path))

      // In standalone mode a failed original is the only copy of the video.
      // Drop the caller's copy, retry with the original grade, then check cleanup.
      movie = nil
      camera.startRecording()
      try await Task.sleep(for: .seconds(1))
      camera.stopRecording()
      try await waitUntil { movie != nil }
      let workingURL = try #require(movie?.file.url)
      var attempts: [URL] = []
      let standalone = CameraCaptureModel(defaults: defaults, saveVideo: { url in
        attempts.append(url)
        if attempts.count == 1 { throw CocoaError(.fileWriteOutOfSpace) }
        #expect(FileManager.default.fileExists(atPath: url.path))
      })
      await standalone.keep(try #require(movie), movieRecipe: recipe)
      movie = nil
      try await waitUntil { standalone.pendingLookCount == 0 }
      #expect(standalone.unsavedMovieCount == 1)
      #expect(standalone.alertMessage != nil)
      #expect(attempts == [workingURL])
      #expect(FileManager.default.fileExists(atPath: workingURL.path))

      standalone.alertMessage = nil
      standalone.retryUnsavedMovies()
      standalone.retryUnsavedMovies()
      try await waitUntil { standalone.pendingLookCount == 0 }
      #expect(standalone.alertMessage == nil)
      #expect(standalone.recordingCount == 1)
      #expect(standalone.unsavedMovieCount == 0)
      try #require(attempts.count == 3)
      #expect(attempts[1] == workingURL)
      #expect(attempts[2] != workingURL)
      #expect(!FileManager.default.fileExists(atPath: attempts[2].path))
      try await waitUntil { !FileManager.default.fileExists(atPath: workingURL.path) }
    }

    private func waitUntil(_ ready: () -> Bool) async throws {
      for _ in 0..<500 {
        if ready() { return }
        try await Task.sleep(for: .milliseconds(20))
      }
      try #require(ready())
    }

    private func firstBar(_ image: CGImage) -> ArraySlice<UInt8> {
      let source = CIImage(cgImage: image)
      var bytes = [UInt8](repeating: 0, count: 4)
      bytes.withUnsafeMutableBytes { storage in
        FargCIContext.shared.render(
          source, toBitmap: storage.baseAddress!, rowBytes: 4,
          bounds: CGRect(x: 10, y: image.height / 2, width: 1, height: 1),
          format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        )
      }
      return bytes.prefix(3)
    }
  }
#endif
