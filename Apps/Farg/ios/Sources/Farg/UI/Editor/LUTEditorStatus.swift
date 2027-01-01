//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import FargMedia
import Foundation

/// The words that every editor LUT selector uses for a LUT's color-space state.
extension LUT {

  /// Why the editor cannot apply this LUT, or `nil` when it is selectable.
  var editorUnavailableReason: String? {
    switch colorSpaceContractStatus {
    case .unmanaged, .ready:
      return nil
    case .needsReview:
      return "Needs Review"
    case .unsupportedInput:
      return "Unsupported Input"
    case .unsupportedOutput:
      return "Unsupported Output"
    }
  }

  /// The color handling worth disclosing beside a selectable LUT.
  var editorColorNote: String? {
    switch editorRenderMode {
    case .unmanaged:
      return "Unmanaged"
    case .colorManaged(let contract):
      if contract.inputColorSpace == nil || contract.outputColorSpace == nil {
        return "Unmanaged Handoff"
      }
      if contract.requiresFinalRec709Transform {
        return "Final Rec.709 Transform"
      }
      return nil
    case nil:
      return nil
    }
  }

  /// The menu action that opens this LUT's Input and Output editor.
  var colorSpaceContractActionTitle: LocalizedStringResource {
    switch colorSpaceContractStatus {
    case .unmanaged:
      return "Manage LUT Input and Output"
    case .needsReview:
      return "Review LUT Input and Output"
    case .unsupportedInput, .unsupportedOutput:
      return "Change LUT Input and Output"
    case .ready:
      return "Edit LUT Input and Output"
    }
  }
}
