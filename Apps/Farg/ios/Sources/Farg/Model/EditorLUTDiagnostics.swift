//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import FargMedia
import Foundation

/// Ordered, non-blocking diagnostics for the active video and color pipeline.
nonisolated struct EditorColorPipelineDiagnostics: Hashable, Sendable {

  /// A warning about how Farg currently interprets the selected source video.
  let sourceInput: EditorLUTSourceInputDiagnostic?

  /// Boundary disclosures emitted in exact render order.
  let pipeline: [ColorGradePipelineDiagnostic]

  /// Creates diagnostics only when the current path has something to disclose.
  init?(
    pipelinePlan: ColorGradePipelinePlan,
    selectedSourceInput: ColorSpaceDescriptor?,
    inferredSourceInput: ColorSpaceDescriptor?
  ) {
    let expectedInput = pipelinePlan.firstManagedInputBeforeLUT
    let sourceInput = EditorLUTSourceInputDiagnostic.classify(
      selectedSourceInput: selectedSourceInput,
      inferredSourceInput: inferredSourceInput,
      firstManagedPipelineInput: expectedInput
    )
    guard sourceInput != nil || pipelinePlan.diagnostics.isEmpty == false else {
      return nil
    }
    self.sourceInput = sourceInput
    self.pipeline = pipelinePlan.diagnostics
  }
}

extension ColorGradePipelinePlan {

  /// Returns the managed boundary reached directly from the adjusted source.
  ///
  /// An encode after a cube describes a LUT-to-LUT bridge, not a requirement
  /// on the recorded video, so source diagnostics stop at the first LUT.
  nonisolated fileprivate var firstManagedInputBeforeLUT: ColorSpaceDescriptor? {
    for operation in operations {
      switch operation {
      case .encode(let colorSpace):
        return colorSpace
      case .applyLUT:
        return nil
      case .decode:
        continue
      }
    }
    return nil
  }
}

/// A source-video interpretation that may not satisfy the active grade recipe.
nonisolated enum EditorLUTSourceInputDiagnostic: Hashable, Sendable {

  /// Trustworthy metadata identifies a Log source that is still As Recorded.
  case inferredSourceIsAsRecorded(
    inferredSourceInput: ColorSpaceDescriptor,
    pipelineExpectedInput: ColorSpaceDescriptor
  )

  /// Trustworthy metadata conflicts with the explicitly authored source Input.
  case selectedSourceDoesNotMatchInference(
    selectedSourceInput: ColorSpaceDescriptor,
    inferredSourceInput: ColorSpaceDescriptor,
    pipelineExpectedInput: ColorSpaceDescriptor
  )

  /// Farg cannot prove the source encoding while a managed grade input is active.
  case unverifiedAsRecorded(
    pipelineExpectedInput: ColorSpaceDescriptor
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

  /// Determines whether the active managed path has an unsafe source boundary.
  fileprivate static func classify(
    selectedSourceInput: ColorSpaceDescriptor?,
    inferredSourceInput: ColorSpaceDescriptor?,
    firstManagedPipelineInput: ColorSpaceDescriptor?
  ) -> Self? {
    guard let firstManagedPipelineInput else { return nil }

    if let inferredSourceInput {
      guard let selectedSourceInput else {
        return .inferredSourceIsAsRecorded(
          inferredSourceInput: inferredSourceInput,
          pipelineExpectedInput: firstManagedPipelineInput
        )
      }
      guard selectedSourceInput != inferredSourceInput else {
        return nil
      }
      return .selectedSourceDoesNotMatchInference(
        selectedSourceInput: selectedSourceInput,
        inferredSourceInput: inferredSourceInput,
        pipelineExpectedInput: firstManagedPipelineInput
      )
    }

    guard
      selectedSourceInput == nil,
      firstManagedPipelineInput != .Standard.rec709Gamma24
    else {
      return nil
    }
    return .unverifiedAsRecorded(
      pipelineExpectedInput: firstManagedPipelineInput
    )
  }
}
