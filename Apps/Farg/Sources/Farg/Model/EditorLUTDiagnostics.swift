//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// All non-blocking color diagnostics for one LUT against one source video.
///
/// The video's Input describes the encoding of the recorded pixels, while the
/// LUT's Input describes the numeric values accepted by the cube. They are
/// deliberately evaluated as independent contracts because Farg bridges a
/// declared source through linear light into the LUT's declared input space.
nonisolated struct EditorLUTDiagnostics: Hashable, Sendable {

  /// A warning about how Farg currently interprets the selected source video.
  let sourceInput: EditorLUTSourceInputDiagnostic?

  /// A warning owned by the LUT's digest-bound Input/Output contract.
  let lutContract: LUTEditorDiagnostic?

  /// Classifies the warnings exposed by one LUT for the current video state.
  ///
  /// - Returns: `nil` when neither the source interpretation nor the LUT
  ///   contract needs a non-blocking Editor diagnostic.
  init?(
    lut: LUT,
    selectedSourceInput: ColorSpaceDescriptor?,
    inferredSourceInput: ColorSpaceDescriptor?
  ) {
    let sourceInput = EditorLUTSourceInputDiagnostic.classify(
      lut: lut,
      selectedSourceInput: selectedSourceInput,
      inferredSourceInput: inferredSourceInput
    )
    let lutContract = lut.editorDiagnostic
    guard sourceInput != nil || lutContract != nil else {
      return nil
    }
    self.sourceInput = sourceInput
    self.lutContract = lutContract
  }
}

/// A source-video interpretation that may not satisfy the active LUT recipe.
nonisolated enum EditorLUTSourceInputDiagnostic: Hashable, Sendable {

  /// Trustworthy metadata identifies a Log source that is still As Recorded.
  case inferredSourceIsAsRecorded(
    inferredSourceInput: ColorSpaceDescriptor,
    lutExpectedInput: ColorSpaceDescriptor
  )

  /// Trustworthy metadata conflicts with the explicitly authored source Input.
  case selectedSourceDoesNotMatchInference(
    selectedSourceInput: ColorSpaceDescriptor,
    inferredSourceInput: ColorSpaceDescriptor,
    lutExpectedInput: ColorSpaceDescriptor
  )

  /// Farg cannot prove the source encoding while a technical LUT Input is active.
  case unverifiedAsRecorded(
    lutExpectedInput: ColorSpaceDescriptor
  )

  /// The exact source Input that can resolve this warning without guessing.
  var recommendedSourceInput: ColorSpaceDescriptor? {
    switch self {
    case .inferredSourceIsAsRecorded(let inferredSourceInput, _),
      .selectedSourceDoesNotMatchInference(_, let inferredSourceInput, _):
      return inferredSourceInput
    case .unverifiedAsRecorded:
      return nil
    }
  }

  /// Determines whether one ready LUT has an unsafe or unverified source path.
  fileprivate static func classify(
    lut: LUT,
    selectedSourceInput: ColorSpaceDescriptor?,
    inferredSourceInput: ColorSpaceDescriptor?
  ) -> Self? {
    guard case .ready(let contract) = lut.colorSpaceContractStatus else {
      return nil
    }

    if let inferredSourceInput {
      guard let selectedSourceInput else {
        return .inferredSourceIsAsRecorded(
          inferredSourceInput: inferredSourceInput,
          lutExpectedInput: contract.inputColorSpace
        )
      }
      guard selectedSourceInput != inferredSourceInput else {
        return nil
      }
      return .selectedSourceDoesNotMatchInference(
        selectedSourceInput: selectedSourceInput,
        inferredSourceInput: inferredSourceInput,
        lutExpectedInput: contract.inputColorSpace
      )
    }

    guard
      selectedSourceInput == nil,
      contract.inputColorSpace != .Standard.rec709Gamma24
    else {
      return nil
    }
    return .unverifiedAsRecorded(
      lutExpectedInput: contract.inputColorSpace
    )
  }
}
