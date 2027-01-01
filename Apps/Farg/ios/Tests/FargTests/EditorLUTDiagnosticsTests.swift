import Foundation
import Testing

@testable import Farg
@testable import FargMedia

@Suite("Editor color-pipeline diagnostics")
struct EditorColorPipelineDiagnosticsTests {

  @Test @MainActor
  func defaultDaVinciStrategyDisclosesItsManagedPath() throws {
    let model = EditorViewModel(
      library: LUTLibrary(),
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: []
    )
    let diagnostics = try #require(model.colorPipelineDiagnostics)

    #expect(diagnostics.sourceInput != nil)
    #expect(
      diagnostics.pipeline == [
        .managedOutputToDelivery(
          colorSpace: .DaVinci.wideGamutIntermediate,
          from: .daVinciWideGamutIntermediate
        )
      ]
    )
  }

  @Test
  func inferredLogLeftAsRecordedProducesSourceWarning() throws {
    let diagnostics = try #require(
      EditorColorPipelineDiagnostics(
        pipelinePlan: try makeDaVinciPlan(
          output: .Standard.rec709Gamma24
        ),
        selectedSourceInput: nil,
        inferredSourceInput: .Apple.appleLogBT2020
      )
    )

    switch diagnostics.sourceInput {
    case .inferredSourceIsAsRecorded(
      let inferredSourceInput,
      let pipelineExpectedInput
    ):
      #expect(inferredSourceInput == .Apple.appleLogBT2020)
      #expect(pipelineExpectedInput == .DaVinci.wideGamutIntermediate)
    case .selectedSourceDoesNotMatchInference, .unverifiedAsRecorded, nil:
      Issue.record("Expected an inferred As Recorded warning.")
    }
  }

  @Test
  func explicitSourceThatConflictsWithInferenceProducesMismatch() throws {
    let diagnostics = try #require(
      EditorColorPipelineDiagnostics(
        pipelinePlan: try makeDaVinciPlan(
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
      let pipelineExpectedInput
    ):
      #expect(selectedSourceInput == .Sony.sLog3SGamut3Cine)
      #expect(inferredSourceInput == .Apple.appleLogBT2020)
      #expect(pipelineExpectedInput == .DaVinci.wideGamutIntermediate)
    case .inferredSourceIsAsRecorded, .unverifiedAsRecorded, nil:
      Issue.record("Expected an explicit source mismatch warning.")
    }
  }

  @Test
  func matchingSourceInferenceClearsTheSourceWarning() throws {
    let diagnostics = EditorColorPipelineDiagnostics(
      pipelinePlan: try makeDaVinciPlan(
        output: .Standard.rec709Gamma24
      ),
      selectedSourceInput: .Apple.appleLogBT2020,
      inferredSourceInput: .Apple.appleLogBT2020
    )

    #expect(diagnostics == nil)
  }

  @Test
  func unverifiedAsRecordedProducesWarningForManagedTechnicalInput() throws {
    let diagnostics = try #require(
      EditorColorPipelineDiagnostics(
        pipelinePlan: try makeDaVinciPlan(
          output: .Standard.rec709Gamma24
        ),
        selectedSourceInput: nil,
        inferredSourceInput: nil
      )
    )

    switch diagnostics.sourceInput {
    case .unverifiedAsRecorded(let pipelineExpectedInput):
      #expect(pipelineExpectedInput == .DaVinci.wideGamutIntermediate)
    case .inferredSourceIsAsRecorded,
      .selectedSourceDoesNotMatchInference,
      nil:
      Issue.record("Expected an unverified As Recorded warning.")
    }
  }

  @Test
  func unverifiedAsRecordedDoesNotWarnForRec709Input() throws {
    let look = makeManagedLUT(
      input: .Standard.rec709Gamma24,
      output: .Standard.rec709Gamma24
    )
    let diagnostics = EditorColorPipelineDiagnostics(
      pipelinePlan: try ColorGradePipelinePlan(
        inputConversionMode: .noConversion,
        baseLUT: nil,
        lookLUT: look
      ),
      selectedSourceInput: nil,
      inferredSourceInput: nil
    )

    #expect(diagnostics == nil)
  }

  @Test
  func sourceAndFinalOutputDisclosuresCanCoexist() throws {
    let diagnostics = try #require(
      EditorColorPipelineDiagnostics(
        pipelinePlan: try makeDaVinciPlan(
          output: .DaVinci.wideGamutIntermediate
        ),
        selectedSourceInput: nil,
        inferredSourceInput: nil
      )
    )

    #expect(diagnostics.sourceInput != nil)
    #expect(
      diagnostics.pipeline.contains(
        .managedOutputToDelivery(
          colorSpace: .DaVinci.wideGamutIntermediate,
          from: .lut(role: .look, boundary: .output)
        )
      )
    )
  }

  @Test
  func unmanagedBoundariesProduceOrderedNumericHandoffs() throws {
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: makeUnmanagedLUT(),
      lookLUT: nil
    )
    let diagnostics = try #require(
      EditorColorPipelineDiagnostics(
        pipelinePlan: plan,
        selectedSourceInput: nil,
        inferredSourceInput: .Apple.appleLogBT2020
      )
    )

    #expect(diagnostics.sourceInput == nil)
    #expect(
      diagnostics.pipeline == [
        .unmanagedHandoff(
          from: .source,
          to: .lut(role: .base, boundary: .input)
        ),
        .unmanagedOutputToDelivery(
          from: .lut(role: .base, boundary: .output)
        ),
      ]
    )
  }

  @Test
  func baseLUTDoesNotTreatVideoInputAsASourceRequirement() throws {
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: makeManagedLUT(
        input: .DaVinci.wideGamutIntermediate,
        output: .Standard.rec709Gamma24
      ),
      lookLUT: nil
    )
    let diagnostics = try #require(
      EditorColorPipelineDiagnostics(
        pipelinePlan: plan,
        selectedSourceInput: nil,
        inferredSourceInput: .Apple.appleLogBT2020
      )
    )

    #expect(diagnostics.sourceInput == nil)
    #expect(
      diagnostics.pipeline.first
        == .unmanagedHandoff(
          from: .source,
          to: .lut(role: .base, boundary: .input)
        )
    )
  }

  @Test
  func managedEncodeAfterAnUnmanagedBaseIsNotASourceRequirement() throws {
    let look = makeManagedLUT(
      input: .DaVinci.wideGamutIntermediate,
      output: .Standard.rec709Gamma24
    )
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: makeUnmanagedLUT(),
      lookLUT: look
    )
    let diagnostics = try #require(
      EditorColorPipelineDiagnostics(
        pipelinePlan: plan,
        selectedSourceInput: nil,
        inferredSourceInput: .Apple.appleLogBT2020
      )
    )

    #expect(diagnostics.sourceInput == nil)
    #expect(
      diagnostics.pipeline.contains(
        .unmanagedHandoff(
          from: .lut(role: .base, boundary: .output),
          to: .lut(role: .look, boundary: .input)
        )
      )
    )
  }

  private func makeDaVinciPlan(
    output: ColorSpaceDescriptor
  ) throws -> ColorGradePipelinePlan {
    try ColorGradePipelinePlan(
      inputConversionMode: .daVinciWideGamutIntermediate,
      baseLUT: nil,
      lookLUT: makeManagedLUT(
        input: .DaVinci.wideGamutIntermediate,
        output: output
      )
    )
  }

  private func makeManagedLUT(
    input: ColorSpaceDescriptor,
    output: ColorSpaceDescriptor
  ) -> LUT {
    let digest = "test-digest"
    return LUT(
      id: "managed-\(input.id)-\(output.id)",
      name: "Managed LUT",
      format: .cube,
      dimension: 33,
      storedFileName: "managed.cube",
      contentDigest: digest,
      colorSpaceContract: LUTColorSpaceContract(
        contentDigest: digest,
        inputColorSpaceID: input.id,
        outputColorSpaceID: output.id
      )
    )
  }

  private func makeUnmanagedLUT() -> LUT {
    LUT(
      id: "unmanaged",
      name: "Unmanaged LUT",
      format: .cube,
      dimension: 33,
      storedFileName: "unmanaged.cube"
    )
  }
}
