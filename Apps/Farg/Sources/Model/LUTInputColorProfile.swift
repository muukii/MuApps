//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// Describes how one clip is interpreted before a creative LUT is evaluated.
///
/// A profile is source metadata authored by the user, so it belongs to the
/// individual `VideoClip` rather than the shared Look controls. Camera Log
/// profiles are converted to DaVinci Wide Gamut / Intermediate only while a
/// LUT is active; Färg has no implicit display transform for that intermediate.
nonisolated enum LUTInputColorProfile: String, CaseIterable, Hashable, Sendable,
  Identifiable
{

  /// Preserves Färg's existing color-managed source path without an analytic
  /// camera-Log transform.
  case asRecorded

  /// Leica L-Log using the modern BT.2020 primaries defined by Leica.
  ///
  /// The legacy Leica SL (Typ 601) BT.709 variant is intentionally not covered.
  case leicaLLogRec2020

  /// Insta360's published 10-bit I-Log transfer function in BT.2020.
  ///
  /// This does not claim compatibility with earlier I-Log implementations for
  /// which Insta360 has not published the same numeric contract.
  case insta360ILog10Bit

  /// Apple Log with BT.2020 primaries.
  case appleLog

  /// Apple Log 2 with Apple Wide Gamut primaries.
  case appleLog2

  var id: Self { self }

  /// The concise manufacturer-authored profile name shown in the picker.
  var title: LocalizedStringResource {
    switch self {
    case .asRecorded:
      "As Recorded"
    case .leicaLLogRec2020:
      "Leica L-Log (Rec.2020)"
    case .insta360ILog10Bit:
      "Insta360 I-Log (10-bit)"
    case .appleLog:
      "Apple Log"
    case .appleLog2:
      "Apple Log 2"
    }
  }

  /// Explains the transform owned by this choice without implying a display
  /// transform or automatic camera detection.
  var detail: LocalizedStringResource {
    switch self {
    case .asRecorded:
      "No input color transform"
    case .leicaLLogRec2020, .insta360ILog10Bit, .appleLog, .appleLog2:
      "DaVinci Wide Gamut / Intermediate before LUT"
    }
  }

  /// Whether the profile has an official analytic transform implemented by
  /// `CameraLogDecodeFeature`.
  var hasAnalyticTransform: Bool {
    self != .asRecorded
  }

  /// Numeric selector passed to the Metal camera-Log decode kernel.
  ///
  /// Values are mirrored in `InputColorTransformKernels.metal`; keep additions
  /// synchronized with the kernel's switch statement.
  var kernelCode: Float {
    switch self {
    case .asRecorded:
      0
    case .leicaLLogRec2020:
      1
    case .insta360ILog10Bit:
      2
    case .appleLog:
      3
    case .appleLog2:
      4
    }
  }
}
