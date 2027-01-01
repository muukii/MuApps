import BrightroomParametric
import Foundation
import Observation
import StateGraph
import Testing
import ToneCurveUI

@testable import Farg
@testable import FargMedia

@Suite("Editor color-grade session state")
@MainActor
struct EditorViewModelTests {

  @Test
  func newEditorSessionDefaultsToDaVinciIntermediate() {
    let model = makeModel()

    #expect(
      model.inputConversionMode == .daVinciWideGamutIntermediate
    )
  }

  @Test
  func baseAndLookSelectionsUpdateIndependently() {
    let model = EditorViewModel(
      library: LUTLibrary(),
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: []
    )

    model.selectedBaseLUTID = "base-a"
    model.selectedBaseLUTID = "base-b"
    model.selectedLookLUTID = "look-a"

    #expect(model.selectedBaseLUTID == "base-b")
    #expect(model.selectedLookLUTID == "look-a")
  }

  @Test
  func reconciliationClearsMissingSelection() {
    let model = EditorViewModel(
      library: LUTLibrary(),
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: []
    )
    model.selectedBaseLUTID = "removed-base"
    model.selectedLookLUTID = "removed-look"

    model.reconcileSelectedLUTs()

    #expect(model.selectedBaseLUTID == nil)
    #expect(model.selectedLookLUTID == nil)
  }

  @Test
  func reconciliationKeepsAnUnmanagedExistingLUTInBothRoles() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let library = fixture.library
    let lut = try fixture.importIdentity()
    try library.setColorSpaceContract(
      for: lut.id,
      inputColorSpaceID: nil,
      outputColorSpaceID: nil
    )
    let model = EditorViewModel(
      library: library,
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: []
    )
    model.selectedBaseLUTID = lut.id
    model.selectedLookLUTID = lut.id

    model.reconcileSelectedLUTs()

    #expect(model.selectedBaseLUTID == lut.id)
    #expect(model.selectedLookLUTID == lut.id)
  }

  @Test
  func reconciliationKeepsANonRec709OutputWithSupportedFinalTransform() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let library = fixture.library
    let lut = try fixture.importIdentity()
    try library.setColorSpaceContract(
      for: lut.id,
      inputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id,
      outputColorSpaceID:
        ColorSpaceDescriptor.DaVinci.wideGamutIntermediate.id
    )
    defer {
      try? library.setColorSpaceContract(
        for: lut.id,
        inputColorSpaceID: nil,
        outputColorSpaceID: nil
      )
    }
    let model = EditorViewModel(
      library: library,
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: []
    )
    model.selectedLookLUTID = lut.id

    model.reconcileSelectedLUTs()

    #expect(model.selectedLookLUTID == lut.id)
  }

  @Test
  func separateEditorSessionsHaveSeparateOwnersAndAuthoredState() {
    let library = LUTLibrary()
    let defaultVideoFolder = DefaultVideoFolderStore()
    let previewSamples = LUTPreviewSampleLibrary()
    let first = EditorViewModel(
      library: library,
      defaultVideoFolder: defaultVideoFolder,
      previewSamples: previewSamples,
      initialClips: []
    )
    let second = EditorViewModel(
      library: library,
      defaultVideoFolder: defaultVideoFolder,
      previewSamples: previewSamples,
      initialClips: []
    )

    first.whiteBalance = WhiteBalanceAdjustment(temperature: 400, tint: -5)
    first.exposure = ExposureAdjustment(ev: 0.5)
    var firstCurves = first.toneCurve.curves
    _ = firstCurves.red.insertPoint(input: 0.5, output: 0.65)
    first.toneCurve = IdentifiedToneCurves(curves: firstCurves)
    var firstColorMixer = first.colorMixer
    firstColorMixer[.blue] = ColorMixerFeature.BandCorrection(
      hue: -12,
      saturation: 24,
      luminance: 8
    )
    first.colorMixer = firstColorMixer

    #expect(first !== second)
    #expect(first.id == ObjectIdentifier(first))
    #expect(second.id == ObjectIdentifier(second))
    #expect(first.exposure.ev == 0.5)
    #expect(second.exposure.isNeutral)
    #expect(first.whiteBalance.temperature == 400)
    #expect(first.whiteBalance.tint == -5)
    #expect(second.whiteBalance.isNeutral)
    #expect(first.toneCurve.curves.isDefault == false)
    #expect(first.toneCurve[.red].isDefault == false)
    #expect(first.toneCurve[.y].isDefault)
    #expect(second.toneCurve.curves.isDefault)
    #expect(first.colorMixer.blue.saturation == 24)
    #expect(second.colorMixer.isIdentity)
    #expect(first.preview !== second.preview)
  }

  @Test
  func videoInputNodeKeepsIdentityAndPublishesAuthoredChanges() async {
    let clip = makeClip()
    let videoInputNode = clip.lutInputColorSpaceNode

    #expect(videoInputNode === clip.lutInputColorSpaceNode)

    await confirmation(expectedCount: 1) { confirmation in
      withObservationTracking {
        _ = videoInputNode.wrappedValue
      } onChange: {
        confirmation.confirm()
      }

      videoInputNode.wrappedValue = .Apple.appleLogBT2020
      await Task.yield()
    }

    #expect(clip.lutInputColorSpace == .Apple.appleLogBT2020)
  }

  @Test
  func previewRenderPlanTracksGraphBackedEditorInputs() async {
    let firstClip = makeClip()
    let secondClip = makeClip()
    let model = makeModel(initialClips: [firstClip])
    var observedPlans: [EditorPreviewRenderPlan] = []

    let subscription = withGraphTracking {
      withGraphTrackingMap(
        { model.previewRenderPlan },
        onChange: { observedPlans.append($0) }
      )
    }
    defer { subscription.cancel() }

    #expect(observedPlans.count == 1)
    #expect(observedPlans[0].clipInput?.clipID == firstClip.id)

    model.exposure = ExposureAdjustment(ev: 0.5)
    await waitUntil { observedPlans.last?.exposure.ev == 0.5 }
    #expect(observedPlans.last?.exposure.ev == 0.5)

    var colorMixer = model.colorMixer
    colorMixer[.orange] = ColorMixerFeature.BandCorrection(hue: 18)
    model.colorMixer = colorMixer
    await waitUntil { observedPlans.last?.colorMixer.orange.hue == 18 }
    #expect(observedPlans.last?.colorMixer.orange.hue == 18)

    let lutInput = ColorSpaceDescriptor.Sony.sLog3SGamut3Cine
    firstClip.lutInputColorSpace = lutInput
    await waitUntil {
      observedPlans.last?.clipInput?.lutInputColorSpace == lutInput
    }
    #expect(observedPlans.last?.clipInput?.lutInputColorSpace == lutInput)

    model.append(clips: [secondClip])
    model.selectClip(id: secondClip.id)
    await waitUntil { observedPlans.last?.clipInput?.clipID == secondClip.id }
    #expect(observedPlans.last?.clipInput?.clipID == secondClip.id)
  }

  @Test
  func colorMixerChangeRequiresOnlyAParametricDocumentUpdate() {
    let model = makeModel()
    let previous = model.makeRenderPlan()
    var colorMixer = model.colorMixer
    colorMixer[.green] = ColorMixerFeature.BandCorrection(saturation: 20)
    model.colorMixer = colorMixer

    let updated = model.makeRenderPlan()

    #expect(updated.recipeChange(comparedTo: previous) == .frameFeature)
  }

  @Test
  func previewRenderPlanTracksLUTLibraryRevision() async throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let library = fixture.library
    let lut = try fixture.importIdentity()
    let model = makeModel(library: library)
    var observedPlans: [EditorPreviewRenderPlan] = []

    let subscription = withGraphTracking {
      withGraphTrackingMap(
        { model.previewRenderPlan },
        onChange: { observedPlans.append($0) }
      )
    }
    defer { subscription.cancel() }

    let initialRevision = try #require(observedPlans.first).libraryRevision
    try library.setColorSpaceContract(
      for: lut.id,
      inputColorSpaceID: nil,
      outputColorSpaceID: nil
    )

    await waitUntil { observedPlans.last?.libraryRevision != initialRevision }
    #expect(observedPlans.last?.libraryRevision != initialRevision)
    #expect(observedPlans.count == 2)
  }

  private func waitUntil(
    _ condition: @MainActor () -> Bool
  ) async {
    for _ in 0..<10_000 {
      guard condition() == false else { return }
      await Task.yield()
    }
    Issue.record("Timed out waiting for graph tracking update.")
  }

  private func makeModel(
    library: LUTLibrary = LUTLibrary(),
    initialClips: [VideoClip] = []
  ) -> EditorViewModel {
    EditorViewModel(
      library: library,
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: initialClips
    )
  }

  private func makeClip() -> VideoClip {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("mov")
    return VideoClip(
      source: VideoSource(appOwnedURL: url),
      displayName: "Clip",
      colorInfo: .sdrRec709
    )
  }
}
