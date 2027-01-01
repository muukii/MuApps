import Foundation
import Testing

@testable import Farg
@testable import FargMedia

@Suite("LUT color-space contracts")
struct LUTColorSpaceContractTests {

  @Test
  func legacyLUTMetadataDecodesAsUnmanaged() throws {
    let data = Data(
      """
      {
        "id": "legacy",
        "name": "Legacy LUT",
        "format": "cube",
        "dimension": 33,
        "storedFileName": "legacy.cube"
      }
      """.utf8
    )

    let lut = try JSONDecoder().decode(LUT.self, from: data)

    #expect(lut.contentDigest == nil)
    #expect(lut.colorSpaceContract == nil)
    #expect(lut.colorSpaceContractStatus == .unmanaged)
    #expect(lut.editorRenderMode == .unmanaged)
    #expect(lut.editorDiagnostic == .unmanaged)
  }

  @Test
  func exactDigestAndSupportedTagsResolveAReadyContract() {
    let lut = makeLUT(
      digest: "same",
      contractDigest: "same",
      input: .Sony.sLog3SGamut3Cine,
      output: .Standard.rec709Gamma24
    )

    #expect(
      lut.colorSpaceContractStatus
        == .ready(
          ResolvedLUTColorSpaceContract(
            inputColorSpace: .Sony.sLog3SGamut3Cine,
            outputColorSpace: .Standard.rec709Gamma24
          )
        )
    )
    #expect(lut.resolvedColorSpaceContract?.requiresFinalRec709Transform == false)
    #expect(
      lut.editorRenderMode
        == .colorManaged(
          ResolvedLUTColorSpaceContract(
            inputColorSpace: .Sony.sLog3SGamut3Cine,
            outputColorSpace: .Standard.rec709Gamma24
          )
        )
    )
    #expect(lut.editorDiagnostic == nil)
  }

  @Test
  func nonRec709OutputIsReadyWithAFinalTransformWarning() {
    let lut = makeLUT(
      digest: "same",
      contractDigest: "same",
      input: .Sony.sLog3SGamut3Cine,
      output: .DaVinci.wideGamutIntermediate
    )

    let resolved = lut.resolvedColorSpaceContract

    #expect(
      resolved
        == ResolvedLUTColorSpaceContract(
          inputColorSpace: .Sony.sLog3SGamut3Cine,
          outputColorSpace: .DaVinci.wideGamutIntermediate
        )
    )
    #expect(resolved?.requiresFinalRec709Transform == true)
    #expect(
      lut.editorDiagnostic
        == .finalRec709Transform(
          outputColorSpace: .DaVinci.wideGamutIntermediate
        )
    )
  }

  @Test
  func oneManagedBoundaryResolvesWithoutInventingTheOther() {
    let inputManaged = makeLUT(
      digest: "same",
      contractDigest: "same",
      input: .Sony.sLog3SGamut3Cine
    )
    let outputManaged = makeLUT(
      digest: "same",
      contractDigest: "same",
      output: .Standard.rec709Gamma24
    )

    #expect(
      inputManaged.resolvedColorSpaceContract
        == ResolvedLUTColorSpaceContract(
          inputColorSpace: .Sony.sLog3SGamut3Cine,
          outputColorSpace: nil
        )
    )
    #expect(
      outputManaged.resolvedColorSpaceContract
        == ResolvedLUTColorSpaceContract(
          inputColorSpace: nil,
          outputColorSpace: .Standard.rec709Gamma24
        )
    )
    #expect(inputManaged.editorDiagnostic == .unmanaged)
    #expect(outputManaged.editorDiagnostic == .unmanaged)
  }

  @Test
  func identicalReplacementPreservesTheContract() {
    let previous = makeLUT(
      digest: "same",
      contractDigest: "same",
      input: .Sony.sLog3SGamut3Cine,
      output: .Standard.rec709Gamma24
    )
    var replacement = makeLUT(digest: "same")

    replacement.reconcileColorSpaceContract(afterReplacing: previous)

    #expect(replacement.colorSpaceContract == previous.colorSpaceContract)
    #expect(replacement.colorSpaceContractStatus == previous.colorSpaceContractStatus)
  }

  @Test
  func changedReplacementClearsTagsAndRequiresReview() {
    let previous = makeLUT(
      digest: "old",
      contractDigest: "old",
      input: .Sony.sLog3SGamut3Cine,
      output: .Standard.rec709Gamma24
    )
    var replacement = makeLUT(digest: "new")

    replacement.reconcileColorSpaceContract(afterReplacing: previous)

    #expect(replacement.colorSpaceContract == nil)
    #expect(replacement.colorSpaceContractRequiresReview == true)
    #expect(replacement.colorSpaceContractStatus == .needsReview)
    #expect(replacement.editorRenderMode == nil)
    #expect(replacement.editorDiagnostic == nil)
  }

  @Test
  func changedReplacementRemainsUnmanagedWithoutAManagedAssignment() {
    let previous = makeLUT(digest: "old")
    var replacement = makeLUT(digest: "new")

    replacement.reconcileColorSpaceContract(afterReplacing: previous)

    #expect(replacement.colorSpaceContract == nil)
    #expect(replacement.colorSpaceContractRequiresReview == false)
    #expect(replacement.colorSpaceContractStatus == .unmanaged)
    #expect(replacement.editorRenderMode == .unmanaged)
  }

  @Test
  func sha256UsesTheExactFileBytes() throws {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
    try Data("abc".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    #expect(
      try LUTContentDigest.sha256(of: url)
        == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    )
  }

  private func makeLUT(
    digest: String,
    contractDigest: String? = nil,
    input: ColorSpaceDescriptor? = nil,
    output: ColorSpaceDescriptor? = nil
  ) -> LUT {
    LUT(
      id: "test-lut",
      name: "Test LUT",
      format: .cube,
      dimension: 2,
      storedFileName: "test.cube",
      contentDigest: digest,
      colorSpaceContract: contractDigest.map {
        LUTColorSpaceContract(
          contentDigest: $0,
          inputColorSpaceID: input?.id,
          outputColorSpaceID: output?.id
        )
      }
    )
  }
}
