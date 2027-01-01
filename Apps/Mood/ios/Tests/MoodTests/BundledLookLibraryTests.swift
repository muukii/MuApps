//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import Camera
import CoreImage
import CoreMedia
import Foundation
import Testing

@testable import FargCamera
@testable import FargMedia

@MainActor
struct BundledLookLibraryTests {

  @Test
  func appShipsOrderedManagedLooksForThePickerAndMovieRenderer() throws {
    let library = BundledLookLibrary(bundle: .main)
    let looks = library.luts(in: .look)
    #expect(library.luts(in: .base).isEmpty)
    #expect(looks.map(\.id) == ["mood.look.a249", "mood.look.amber", "mood.look.tide", "mood.look.silver"])
    #expect(looks.map(\.name) == ["A_249", "Amber", "Tide", "Silver"])

    for look in looks {
      let contract = try #require(look.resolvedColorSpaceContract)
      let input: ColorSpaceDescriptor = look.id == "mood.look.a249"
        ? .DaVinci.wideGamutIntermediate : .Standard.rec709Gamma24
      #expect(contract.inputColorSpace == input)
      #expect(contract.outputColorSpace == .Standard.rec709Gamma24)

      let monitor = try CameraMonitor(profile: .standard, lookID: look.id, library: library)
      let movie = try #require(monitor.movieRecipe)
      let plan = movie.frame.colorGradePipeline
      #expect(plan.lookLUT == look)
      let preview = try library.previewColorGradeRecipe(for: plan)
      let thumbnail = try #require(preview.lookRecipe)
      let cube = try ColorCubeFeature(contentsOfCubeFile: thumbnail.fileURL)
      #expect(try library.feature(for: look).cubeData == cube.cubeData)
    }
  }

  @Test
  func a249ReceivesDaVinciIntermediateDirectlyInPreviewAndRecording() throws {
    let library = BundledLookLibrary(bundle: .main)
    let look = try #require(library.lut(id: "mood.look.a249"))
    #expect(look.dimension == 65)
    let profiles: [VideoRecordingProfile] = [.standard, .appleLog, .appleLog2]
    for profile in profiles {
      let monitor = try CameraMonitor(profile: profile, lookID: look.id, library: library)
      let plan = monitor.recipe.colorGradePipeline
      #expect(monitor.recipe.lutInputColorSpace == profile.videoInputColorSpace)
      #expect(plan.operations == [
        .encode(.DaVinci.wideGamutIntermediate),
        .applyLUT(.look),
        .decode(.Standard.rec709Gamma24),
      ])
      #expect(monitor.movieRecipe?.frame.colorGradePipeline == plan)
    }
  }

  @Test
  func bundledLooksRenderThroughTheMediaFramework() throws {
    let library = BundledLookLibrary(bundle: .main)
    let bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
    let destination = FargVideoOutputColorSpace.rec709.coreMediaDeliveryColorSpace

    func pixel(_ id: String, color: CIColor) throws -> (red: Int, green: Int, blue: Int) {
      let monitor = try CameraMonitor(profile: .standard, lookID: id, library: library)
      let frame = monitor.recipe
      let renderer = FargFrameRenderer(
        outputColorSpace: destination,
        deliveryMode: frame.colorGradePipeline.deliveryMode
      )
      let image = try renderer.render(
        CIImage(color: color).cropped(to: bounds),
        feature: frame.feature, extent: bounds, time: .zero
      )
      var bytes = [UInt8](repeating: 0, count: 4)
      bytes.withUnsafeMutableBytes { storage in
        FargCIContext.shared.render(
          image, toBitmap: storage.baseAddress!, rowBytes: 4, bounds: bounds,
          format: .RGBA8, colorSpace: destination
        )
      }
      return (Int(bytes[0]), Int(bytes[1]), Int(bytes[2]))
    }

    let gray = CIColor(red: 0.5, green: 0.5, blue: 0.5)
    let a249 = try pixel("mood.look.a249", color: gray)
    #expect(a249.blue > a249.red)
    #expect(a249.green > a249.red)
    let amber = try pixel("mood.look.amber", color: gray)
    let tide = try pixel("mood.look.tide", color: gray)
    #expect(amber.red > amber.blue + 10)
    #expect(tide.blue > tide.red + 10)
    let silver = try pixel("mood.look.silver", color: CIColor(red: 0.85, green: 0.4, blue: 0.2))
    #expect(silver.red > 20)
    #expect(abs(silver.red - silver.green) <= 2)
    #expect(abs(silver.red - silver.blue) <= 2)
  }

  @Test
  func restoredLookSurvivesProfileChangesAndFallsBackOnceIfItsFileChanges() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    let copy = FileManager.default.temporaryDirectory.appending(path: "\(suite).bundle")
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: copy)
    }

    let camera = CameraCaptureModel(defaults: defaults)
    camera.selectPreview(
      .look("mood.look.tide"), profile: .standard, library: BundledLookLibrary(bundle: .main)
    )
    let restored = CameraCaptureModel(defaults: defaults)
    restored.restorePreview(profile: .appleLog, library: BundledLookLibrary(bundle: .main))
    #expect(restored.previewSelection == .look("mood.look.tide"))
    #expect(restored.monitor?.recipe.lutInputColorSpace == .Apple.appleLogBT2020)

    // Simulate an app update that accidentally replaced one file without
    // updating its digest-bound color-space contract.
    let source = try #require(Bundle.main.resourceURL).appending(path: "Looks")
    let looks = copy.appending(path: "Looks")
    try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: source, to: looks)
    let replacement = try Data(contentsOf: looks.appending(path: "Silver.cube"))
    try replacement.write(to: looks.appending(path: "Tide.cube"))
    let updated = BundledLookLibrary(bundle: try #require(Bundle(url: copy)))
    #expect(updated.luts(in: .look).map(\.name) == ["A_249", "Amber", "Silver"])

    let fallback = CameraCaptureModel(defaults: defaults)
    fallback.restorePreview(profile: .standard, library: updated)
    #expect(fallback.previewSelection == .original)
    #expect(fallback.alertMessage != nil)
    let next = CameraCaptureModel(defaults: defaults)
    next.restorePreview(profile: .standard, library: updated)
    #expect(next.previewSelection == .original)
    #expect(next.alertMessage == nil)
  }
}
