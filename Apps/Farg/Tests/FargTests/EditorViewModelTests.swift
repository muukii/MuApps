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
}
