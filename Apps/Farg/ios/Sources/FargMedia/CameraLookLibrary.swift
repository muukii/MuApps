//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import Foundation

/// The camera and renderers only read LUTs. The host owns catalog changes and
/// invalidates any cached features before publishing a new revision.
@MainActor
package protocol CameraLookLibrary: AnyObject {
  var luts: [LUT] { get }
  var revision: UInt { get }
  func resolveURL(_ lut: LUT) -> URL
  func feature(for lut: LUT) throws -> ColorCubeFeature
}

package nonisolated enum CameraLookLibraryError: LocalizedError {
  case missingLUT
  case colorSpaceContractNotReady(String)

  package var errorDescription: String? {
    switch self {
    case .missingLUT:
      "This LUT is no longer in the library."
    case .colorSpaceContractNotReady(let name):
      "Set a supported Input and Output for \(name)."
    }
  }
}

extension CameraLookLibrary {

  package func lut(id: String) -> LUT? {
    luts.first { $0.id == id }
  }

  package func luts(in collection: LUTCollection) -> [LUT] {
    luts.filter { $0.collection == collection }
  }

  /// Resolves only the file metadata needed by the thumbnail renderer.
  ///
  /// Unlike `feature(for:)`, this path does not retain every decoded cube in the
  /// live editing cache. The preview renderer owns a separate cost-limited cache.
  /// Callers must choose whether an Unmanaged LUT follows Editor compatibility
  /// or inspects the source's direct pixel values.
  package func previewRecipe(
    for lut: LUT,
    unmanagedContractRendering: LUTPreviewUnmanagedContractRendering =
      .editorCompatibility
  ) throws -> LUTPreviewRecipe {
    let renderMode: LUTPreviewRenderMode
    switch lut.colorSpaceContractStatus {
    case .unmanaged:
      renderMode = .unmanaged(unmanagedContractRendering)
    case .ready(let contract):
      renderMode = .colorManaged(contract)
    case .needsReview, .unsupportedInput, .unsupportedOutput:
      throw CameraLookLibraryError.colorSpaceContractNotReady(lut.name)
    }
    return LUTPreviewRecipe(
      lut: lut,
      lutID: lut.id,
      name: lut.name,
      format: lut.format,
      fileURL: resolveURL(lut),
      renderMode: renderMode
    )
  }

  /// Resolves the file-backed payloads required by a fixed color-grade plan.
  package func previewColorGradeRecipe(
    for plan: ColorGradePipelinePlan
  ) throws -> LUTPreviewColorGradeRecipe {
    let baseRecipe: LUTPreviewRecipe?
    if plan.operations.contains(.applyLUT(.base)), let baseLUT = plan.baseLUT {
      baseRecipe = try previewRecipe(for: baseLUT)
    } else {
      baseRecipe = nil
    }
    let lookRecipe: LUTPreviewRecipe?
    if plan.operations.contains(.applyLUT(.look)), let lookLUT = plan.lookLUT {
      lookRecipe = try previewRecipe(for: lookLUT)
    } else {
      lookRecipe = nil
    }
    return LUTPreviewColorGradeRecipe(
      plan: plan,
      baseRecipe: baseRecipe,
      lookRecipe: lookRecipe
    )
  }
}

extension LUT.Format {
  package nonisolated func loadFeature(
    url: URL, id: LUT.ID, name: String
  ) throws -> ColorCubeFeature {
    switch self {
    case .cube:
      try ColorCubeFeature(contentsOfCubeFile: url, name: name, id: id)
    case .image:
      try ColorCubeFeature(contentsOfCubeImage: url, name: name, id: id)
    }
  }
}
