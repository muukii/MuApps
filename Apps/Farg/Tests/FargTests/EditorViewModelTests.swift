import Foundation
import Observation
import StateGraph
import Testing
import ToneCurveCore

@testable import Farg

@Suite("Editor LUT session state")
@MainActor
struct EditorViewModelTests {

  @Test
  func selectingAnotherLUTUpdatesTheGraphSelection() {
    let model = EditorViewModel(
      library: LUTLibrary(),
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: []
    )

    model.selectedLUTID = "lut-a"
    model.selectedLUTID = "lut-b"

    #expect(model.selectedLUTID == "lut-b")
  }

  @Test
  func reconciliationClearsMissingSelection() {
    let model = EditorViewModel(
      library: LUTLibrary(),
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: []
    )
    model.selectedLUTID = "removed-lut"

    model.reconcileSelectedLUT()

    #expect(model.selectedLUTID == nil)
  }

  @Test
  func reconciliationKeepsAnUnknownExistingLUT() throws {
    let library = LUTLibrary()
    let lut = try #require(library.luts.first)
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
    model.selectedLUTID = lut.id

    model.reconcileSelectedLUT()

    #expect(model.selectedLUTID == lut.id)
  }

  @Test
  func reconciliationKeepsANonRec709OutputWithSupportedFinalTransform() throws {
    let library = LUTLibrary()
    let lut = try #require(library.luts.first)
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
    model.selectedLUTID = lut.id

    model.reconcileSelectedLUT()

    #expect(model.selectedLUTID == lut.id)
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
    var firstToneCurve = first.toneCurve
    _ = firstToneCurve.red.insertPoint(input: 0.5, output: 0.65)
    first.toneCurve = firstToneCurve

    #expect(first !== second)
    #expect(first.id == ObjectIdentifier(first))
    #expect(second.id == ObjectIdentifier(second))
    #expect(first.exposure.ev == 0.5)
    #expect(second.exposure.isNeutral)
    #expect(first.whiteBalance.temperature == 400)
    #expect(first.whiteBalance.tint == -5)
    #expect(second.whiteBalance.isNeutral)
    #expect(first.toneCurve.isNeutral == false)
    #expect(first.toneCurve.red.isNeutral == false)
    #expect(first.toneCurve.y.isNeutral)
    #expect(second.toneCurve.isNeutral)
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
  func previewRenderPlanTracksLUTLibraryRevision() async throws {
    let library = LUTLibrary()
    let lut = try #require(library.luts.first)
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
