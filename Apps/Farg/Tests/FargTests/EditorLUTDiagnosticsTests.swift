import Foundation
import Testing

@testable import Farg

@Suite("Editor LUT diagnostics")
struct EditorLUTDiagnosticsTests {

  @Test @MainActor
  func editorWithoutSelectedLUTHasNoDiagnostics() {
    let model = EditorViewModel(
      library: LUTLibrary(),
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: []
    )

    #expect(model.selectedLUTDiagnostics == nil)
  }

  @Test
  func inferredLogLeftAsRecordedProducesSourceWarning() throws {
    let diagnostics = try #require(
      EditorLUTDiagnostics(
        lut: makeReadyLUT(
          input: .DaVinci.wideGamutIntermediate,
          output: .Standard.rec709Gamma24
        ),
        selectedSourceInput: nil,
        inferredSourceInput: .Apple.appleLogBT2020
      )
    )

    switch diagnostics.sourceInput {
    case .inferredSourceIsAsRecorded(
      let inferredSourceInput,
      let lutExpectedInput
    ):
      #expect(inferredSourceInput == .Apple.appleLogBT2020)
      #expect(lutExpectedInput == .DaVinci.wideGamutIntermediate)
    case .selectedSourceDoesNotMatchInference, .unverifiedAsRecorded, nil:
      Issue.record("Expected an inferred As Recorded warning.")
    }
  }

  @Test
  func explicitSourceThatConflictsWithInferenceProducesMismatch() throws {
    let diagnostics = try #require(
      EditorLUTDiagnostics(
        lut: makeReadyLUT(
          input: .DaVinci.wideGamutIntermediate,
          output: .Standard.rec709Gamma24
        ),
        selectedSourceInput: .Sony.sLog3SGamut3Cine,
        inferredSourceInput: .Apple.appleLogBT2020
      )
    )

    switch diagnostics.sourceInput {
    case .selectedSourceDoesNotMatchInference(
      let selectedSourceInput,
      let inferredSourceInput,
      let lutExpectedInput
    ):
      #expect(selectedSourceInput == .Sony.sLog3SGamut3Cine)
      #expect(inferredSourceInput == .Apple.appleLogBT2020)
      #expect(lutExpectedInput == .DaVinci.wideGamutIntermediate)
    case .inferredSourceIsAsRecorded, .unverifiedAsRecorded, nil:
      Issue.record("Expected an explicit source mismatch warning.")
    }
  }

  @Test
  func matchingSourceInferenceClearsWarningEvenWhenLUTInputDiffers() {
    let diagnostics = EditorLUTDiagnostics(
      lut: makeReadyLUT(
        input: .DaVinci.wideGamutIntermediate,
        output: .Standard.rec709Gamma24
      ),
      selectedSourceInput: .Apple.appleLogBT2020,
      inferredSourceInput: .Apple.appleLogBT2020
    )

    #expect(diagnostics == nil)
  }

  @Test
  func unverifiedAsRecordedProducesWarningForTechnicalLUTInput() throws {
    let diagnostics = try #require(
      EditorLUTDiagnostics(
        lut: makeReadyLUT(
          input: .DaVinci.wideGamutIntermediate,
          output: .Standard.rec709Gamma24
        ),
        selectedSourceInput: nil,
        inferredSourceInput: nil
      )
    )

    switch diagnostics.sourceInput {
    case .unverifiedAsRecorded(let lutExpectedInput):
      #expect(lutExpectedInput == .DaVinci.wideGamutIntermediate)
    case .inferredSourceIsAsRecorded,
      .selectedSourceDoesNotMatchInference,
      nil:
      Issue.record("Expected an unverified As Recorded warning.")
    }
  }

  @Test
  func unverifiedAsRecordedDoesNotWarnForRec709LUTInput() {
    let diagnostics = EditorLUTDiagnostics(
      lut: makeReadyLUT(
        input: .Standard.rec709Gamma24,
        output: .Standard.rec709Gamma24
      ),
      selectedSourceInput: nil,
      inferredSourceInput: nil
    )

    #expect(diagnostics == nil)
  }

  @Test
  func sourceAndFinalOutputWarningsCanCoexist() throws {
    let diagnostics = try #require(
      EditorLUTDiagnostics(
        lut: makeReadyLUT(
          input: .DaVinci.wideGamutIntermediate,
          output: .DaVinci.wideGamutIntermediate
        ),
        selectedSourceInput: nil,
        inferredSourceInput: nil
      )
    )

    #expect(diagnostics.sourceInput != nil)
    switch diagnostics.lutContract {
    case .finalRec709Transform(let outputColorSpace):
      #expect(outputColorSpace == .DaVinci.wideGamutIntermediate)
    case .unknown, nil:
      Issue.record("Expected the final Rec.709 transform warning.")
    }
  }

  @Test
  func unknownContractKeepsItsExistingWarning() throws {
    let diagnostics = try #require(
      EditorLUTDiagnostics(
        lut: LUT(
          id: "unknown-lut",
          name: "Unknown LUT",
          format: .cube,
          dimension: 33,
          storedFileName: "unknown.cube"
        ),
        selectedSourceInput: nil,
        inferredSourceInput: .Apple.appleLogBT2020
      )
    )

    #expect(diagnostics.sourceInput == nil)
    switch diagnostics.lutContract {
    case .unknown:
      break
    case .finalRec709Transform, nil:
      Issue.record("Expected the existing Unknown contract warning.")
    }
  }

  private func makeReadyLUT(
    input: ColorSpaceDescriptor,
    output: ColorSpaceDescriptor
  ) -> LUT {
    let digest = "test-digest"
    return LUT(
      id: "ready-\(input.id)-\(output.id)",
      name: "Ready LUT",
      format: .cube,
      dimension: 33,
      storedFileName: "ready.cube",
      contentDigest: digest,
      colorSpaceContract: LUTColorSpaceContract(
        contentDigest: digest,
        inputColorSpaceID: input.id,
        outputColorSpaceID: output.id
      )
    )
  }
}
