import BrightroomParametric
import CoreImage
import Foundation
import Testing

@testable import Farg

@Suite("Fixed Base and Look pipeline")
struct ColorGradePipelineTests {

  @Test
  func defaultsAreACompleteNoOp() throws {
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .noConversion,
      baseLUT: nil,
      lookLUT: nil
    )

    #expect(plan.isActive == false)
    #expect(plan.operations.isEmpty)
    #expect(plan.diagnostics.isEmpty)
    #expect(plan.deliveryMode == .colorManaged)
  }

  @Test
  func baseIsActiveOnlyWhenItsConversionModeIsSelected() throws {
    let base = makeLUT(id: "base", input: nil, output: nil)
    let inactive = try ColorGradePipelinePlan(
      inputConversionMode: .noConversion,
      baseLUT: base,
      lookLUT: nil
    )
    let active = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: base,
      lookLUT: nil
    )

    #expect(inactive.isActive == false)
    #expect(active.operations == [.applyLUT(.base)])
  }

  @Test
  func inactiveBaseDoesNotBlockTheCurrentRecipeWhenItsContractIsStale() throws {
    let stale = LUT(
      id: "inactive-stale",
      name: "Inactive Stale",
      format: .cube,
      dimension: 33,
      storedFileName: "inactive-stale.cube",
      contentDigest: "new",
      colorSpaceContract: LUTColorSpaceContract(
        contentDigest: "old",
        inputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id,
        outputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id
      )
    )

    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .noConversion,
      baseLUT: stale,
      lookLUT: nil
    )

    #expect(plan.operations.isEmpty)
    #expect(plan.baseLUT == nil)
  }

  @Test
  func sameLUTCanOccupyBothFixedRolesAtFullStrength() throws {
    let shared = makeLUT(
      id: "shared",
      input: .Standard.rec709Gamma24,
      output: .Standard.rec709Gamma24
    )
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: shared,
      lookLUT: shared
    )

    #expect(
      plan.operations == [
        .applyLUT(.base),
        .applyLUT(.look),
        .decode(.Standard.rec709Gamma24),
      ]
    )
    #expect(
      plan.diagnostics.contains(
        .unmanagedHandoff(
          from: .source,
          to: .lut(role: .base, boundary: .input)
        )
      )
    )
  }

  @Test
  func sameLUTUsesDistinctRoleScopedFeatureIdentities() throws {
    let shared = makeLUT(id: "shared-unmanaged", input: nil, output: nil)
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: shared,
      lookLUT: shared
    )
    let materialized = makeIdentityFeature(identifier: shared.id)
    let grade = ColorGradePipelineFeature(
      plan: plan,
      baseLUT: materialized,
      lookLUT: materialized
    )

    #expect(grade.baseLUT?.id != grade.lookLUT?.id)

    let source = CIImage(
      color: CIColor(red: 0.2, green: 0.3, blue: 0.4)
    ).cropped(to: CGRect(x: 0, y: 0, width: 2, height: 2))
    let document = EditingDocument(
      mainTree: MainTree(features: [.effect(grade)])
    )
    _ = try FeatureGraphCompiler().makeOutput(
      from: source,
      document: document
    )
  }

  @Test
  func thumbnailRequestIdentityIncludesItsCandidatePipeline() throws {
    let firstPlan = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: makeLUT(id: "first", input: nil, output: nil),
      lookLUT: nil
    )
    let secondPlan = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: makeLUT(id: "second", input: nil, output: nil),
      lookLUT: nil
    )
    let firstRequest = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .colorGrade(role: .base, lutID: "candidate"),
      libraryRevision: 1,
      exposureEV: 0,
      colorGradePlan: firstPlan
    )
    let secondRequest = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .colorGrade(role: .base, lutID: "candidate"),
      libraryRevision: 1,
      exposureEV: 0,
      colorGradePlan: secondPlan
    )

    #expect(firstRequest != secondRequest)
  }

  @Test
  func differingManagedBoundariesBridgeThroughLinearDisplayP3() throws {
    let base = makeLUT(
      id: "base",
      input: .Sony.sLog3SGamut3Cine,
      output: .Standard.rec709Gamma24
    )
    let look = makeLUT(
      id: "look",
      input: .DaVinci.wideGamutIntermediate,
      output: .Standard.rec709Gamma24
    )
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: base,
      lookLUT: look
    )

    #expect(
      plan.operations == [
        .applyLUT(.base),
        .decode(.Standard.rec709Gamma24),
        .encode(.DaVinci.wideGamutIntermediate),
        .applyLUT(.look),
        .decode(.Standard.rec709Gamma24),
      ]
    )
    #expect(
      plan.diagnostics.contains(
        .managedBridge(
          from: .Standard.rec709Gamma24,
          to: .DaVinci.wideGamutIntermediate,
          fromEndpoint: .lut(role: .base, boundary: .output),
          toEndpoint: .lut(role: .look, boundary: .input)
        )
      )
    )
  }

  @Test
  func anyUnmanagedSidePreservesNumericValuesWithoutInference() throws {
    let base = makeLUT(
      id: "base",
      input: .Sony.sLog3SGamut3Cine,
      output: nil
    )
    let look = makeLUT(
      id: "look",
      input: .DaVinci.wideGamutIntermediate,
      output: .Standard.rec709Gamma24
    )
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: base,
      lookLUT: look
    )

    #expect(
      plan.operations == [
        .applyLUT(.base),
        .applyLUT(.look),
        .decode(.Standard.rec709Gamma24),
      ]
    )
    #expect(
      plan.diagnostics.contains(
        .unmanagedHandoff(
          from: .lut(role: .base, boundary: .output),
          to: .lut(role: .look, boundary: .input)
        )
      )
    )
  }

  @Test
  func baseLUTReceivesSourceValuesWithoutAnImplicitManagedEncode() throws {
    let base = makeLUT(
      id: "managed-base-input",
      input: .Apple.appleLog2WideGamut,
      output: .Standard.rec709Gamma24
    )
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: base,
      lookLUT: nil
    )

    #expect(
      plan.operations == [
        .applyLUT(.base),
        .decode(.Standard.rec709Gamma24),
      ]
    )
    #expect(
      plan.diagnostics.first
        == .unmanagedHandoff(
          from: .source,
          to: .lut(role: .base, boundary: .input)
        )
    )
  }

  @Test
  func daVinciConversionPrecedesTheLook() throws {
    let look = makeLUT(
      id: "look",
      input: .DaVinci.wideGamutIntermediate,
      output: .Standard.rec709Gamma24
    )
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .daVinciWideGamutIntermediate,
      baseLUT: makeLUT(id: "inactive-base", input: nil, output: nil),
      lookLUT: look
    )

    #expect(
      plan.operations == [
        .encode(.DaVinci.wideGamutIntermediate),
        .applyLUT(.look),
        .decode(.Standard.rec709Gamma24),
      ]
    )
    #expect(plan.operations.contains(.applyLUT(.base)) == false)
  }

  @Test
  func unmanagedLookReceivesDaVinciIntermediateNumericValues() throws {
    let look = makeLUT(id: "unmanaged-look", input: nil, output: nil)
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .daVinciWideGamutIntermediate,
      baseLUT: nil,
      lookLUT: look
    )
    let feature = ColorGradePipelineFeature(
      plan: plan,
      baseLUT: nil,
      lookLUT: makeIdentityFeature(identifier: look.id)
    )
    let linearDisplayP3 = SIMD3(0.18, 0.37, 0.05)

    let output = try feature.apply(
      to: makeUnmanagedImage(linearDisplayP3),
      context: FeatureEvaluationContext()
    )
    let actual = sample(output)
    let expected = InputColorTransformReference.encodeDaVinciIntermediate(
      linearDisplayP3
    )

    #expect(plan.deliveryMode == .unmanagedNumeric)
    expectClose(actual, expected, tolerance: 0.002)
    #expect(abs(actual.x - linearDisplayP3.x) > 0.05)
  }

  @Test
  func staleManagedContractFailsClosed() {
    let stale = LUT(
      id: "stale",
      name: "Stale",
      format: .cube,
      dimension: 33,
      storedFileName: "stale.cube",
      contentDigest: "new",
      colorSpaceContract: LUTColorSpaceContract(
        contentDigest: "old",
        inputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id,
        outputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id
      )
    )

    #expect(throws: ColorGradePipelinePlanError.self) {
      try ColorGradePipelinePlan(
        inputConversionMode: .baseLUT,
        baseLUT: stale,
        lookLUT: nil
      )
    }
  }

  private func makeLUT(
    id: String,
    input: ColorSpaceDescriptor?,
    output: ColorSpaceDescriptor?
  ) -> LUT {
    let digest = "digest-\(id)"
    let contract: LUTColorSpaceContract? =
      input == nil && output == nil
      ? nil
      : LUTColorSpaceContract(
        contentDigest: digest,
        inputColorSpaceID: input?.id,
        outputColorSpaceID: output?.id
      )
    return LUT(
      id: id,
      name: id.capitalized,
      format: .cube,
      dimension: 33,
      storedFileName: "\(id).cube",
      contentDigest: digest,
      colorSpaceContract: contract
    )
  }

  private func makeIdentityFeature(identifier: String) -> ColorCubeFeature {
    var values: [Float] = []
    values.reserveCapacity(2 * 2 * 2 * 4)
    for blue in 0..<2 {
      for green in 0..<2 {
        for red in 0..<2 {
          values.append(contentsOf: [
            Float(red),
            Float(green),
            Float(blue),
            1,
          ])
        }
      }
    }
    return ColorCubeFeature(
      id: FeatureID(rawValue: identifier),
      name: "Identity",
      identifier: identifier,
      amount: 1,
      dimension: 2,
      cubeData: values.withUnsafeBufferPointer { Data(buffer: $0) }
    )
  }

  private func makeUnmanagedImage(_ value: SIMD3<Double>) -> CIImage {
    let components: [Float] = [
      Float(value.x),
      Float(value.y),
      Float(value.z),
      1,
    ]
    let data = components.withUnsafeBytes { bytes in
      Data(bytes: bytes.baseAddress!, count: bytes.count)
    }
    return CIImage(
      bitmapData: data,
      bytesPerRow: MemoryLayout<Float>.stride * 4,
      size: CGSize(width: 1, height: 1),
      format: .RGBAf,
      colorSpace: nil
    )
  }

  private func sample(_ image: CIImage) -> SIMD3<Double> {
    var components = [Float](repeating: 0, count: 4)
    components.withUnsafeMutableBytes { bytes in
      FargCIContext.shared.render(
        image,
        toBitmap: bytes.baseAddress!,
        rowBytes: MemoryLayout<Float>.stride * 4,
        bounds: image.extent,
        format: .RGBAf,
        colorSpace: nil
      )
    }
    return SIMD3(
      Double(components[0]),
      Double(components[1]),
      Double(components[2])
    )
  }

  private func expectClose(
    _ actual: SIMD3<Double>,
    _ expected: SIMD3<Double>,
    tolerance: Double,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    #expect(
      abs(actual.x - expected.x) <= tolerance,
      sourceLocation: sourceLocation
    )
    #expect(
      abs(actual.y - expected.y) <= tolerance,
      sourceLocation: sourceLocation
    )
    #expect(
      abs(actual.z - expected.z) <= tolerance,
      sourceLocation: sourceLocation
    )
  }
}
