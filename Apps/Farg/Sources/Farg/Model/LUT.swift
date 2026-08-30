//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// A user-authored color-space contract bound to one exact LUT payload.
///
/// `.cube` and image LUT formats do not carry a standardized declaration of
/// the numeric color spaces they consume and produce. Farg therefore stores
/// stable catalog identifiers beside the app-owned copy and binds them to its
/// SHA-256 digest. Either identifier may be absent while the user is still
/// classifying the LUT.
nonisolated struct LUTColorSpaceContract: Hashable, Codable, Sendable {

  /// SHA-256 digest of the exact bytes this contract describes.
  var contentDigest: String

  /// Color-space identifier expected by the LUT, or `nil` for Unknown.
  var inputColorSpaceID: String?

  /// Color-space identifier produced by the LUT, or `nil` for Unknown.
  var outputColorSpaceID: String?
}

/// A fully resolved contract that Farg can honor in the current renderer.
nonisolated struct ResolvedLUTColorSpaceContract: Hashable, Sendable {

  /// The numeric color space encoded immediately before cube evaluation.
  var inputColorSpace: ColorSpaceDescriptor

  /// The display-referred color space interpreted immediately after the cube.
  var outputColorSpace: ColorSpaceDescriptor

  /// Whether Farg must convert the declared output before Rec.709 delivery.
  var requiresFinalRec709Transform: Bool {
    outputColorSpace != .Standard.rec709Gamma24
  }
}

/// The effective state of a LUT's persisted color-space contract.
nonisolated enum LUTColorSpaceContractStatus: Hashable, Sendable {
  /// One or both tags have not been selected.
  case unknown
  /// The LUT bytes changed, or a persisted catalog identifier no longer exists.
  case needsReview
  /// The input tag is known but Farg cannot currently encode it.
  case unsupportedInput(ColorSpaceDescriptor)
  /// The output tag is known but Farg cannot decode it for final delivery.
  case unsupportedOutput(ColorSpaceDescriptor)
  /// Both tags are current and supported by the single-LUT renderer.
  case ready(ResolvedLUTColorSpaceContract)
}

/// The render boundary available to the interactive Editor for one LUT.
///
/// Unknown contracts deliberately remain distinct from resolved contracts.
/// The Editor may use the compatibility path with a visible diagnostic, while
/// stale or unsupported contracts stay unavailable until the user reviews them.
nonisolated enum LUTEditorRenderMode: Hashable, Sendable {
  /// Evaluates the LUT through Farg's pre-contract compatibility behavior.
  case unmanaged
  /// Honors the LUT's confirmed Input and Output boundary transforms.
  case colorManaged(ResolvedLUTColorSpaceContract)
}

/// A non-blocking color warning for the active LUT in the Editor.
nonisolated enum LUTEditorDiagnostic: Hashable, Sendable {
  /// One or both numeric cube boundaries have not been confirmed.
  case unknown
  /// The confirmed Output requires a final technical Rec.709 conversion.
  case finalRec709Transform(outputColorSpace: ColorSpaceDescriptor)
}

/// A LUT copied from a file or folder the user selected in Files.
///
/// This is lightweight metadata. The heavy `cubeData` is materialized on demand
/// by `LUTLibrary` into a `BrightroomParametric.ColorCubeFeature` and cached.
nonisolated struct LUT: Identifiable, Hashable, Codable, Sendable {

  /// The on-disk encoding of a LUT.
  enum Format: String, Hashable, Codable, Sendable {
    /// An Adobe / DaVinci Resolve `.cube` text 3D LUT.
    case cube
    /// A square image LUT (Hald/CLUT PNG or JPEG).
    case image

    /// Resolves a supported filename extension into its LUT encoding.
    nonisolated init?(fileExtension: String) {
      switch fileExtension.lowercased() {
      case "cube":
        self = .cube
      case "png", "jpg", "jpeg":
        self = .image
      default:
        return nil
      }
    }
  }

  /// The linked folder entry that produced an app-owned LUT copy.
  ///
  /// `storedFileName` remains the rendering source; this metadata only records
  /// where a future folder synchronization should look for updates.
  struct LinkedFolderOrigin: Hashable, Codable, Sendable {
    /// The persistent linked-folder identity.
    var folderID: String
    /// The recursive path below the linked directory.
    var relativePath: String
    /// File metadata captured when this copy was last synchronized.
    var fingerprint: LUTFileFingerprint
  }

  /// A stable identity used as both the persisted id and the `FeatureID` seed.
  var id: String
  /// The user-facing display name.
  var name: String
  /// The LUT encoding.
  var format: Format
  /// The cube dimension (display only; image LUTs re-infer at materialization).
  var dimension: Int
  /// The app-owned file inside the LUT Application Support directory.
  var storedFileName: String
  /// SHA-256 digest of the current app-owned bytes.
  ///
  /// Legacy records leave this `nil` until the first contract edit or file
  /// replacement, avoiding a synchronous migration over every stored LUT.
  var contentDigest: String? = nil
  /// User-authored Input and Output tags for one exact content digest.
  var colorSpaceContract: LUTColorSpaceContract? = nil
  /// Whether a file replacement cleared a previously authored contract.
  ///
  /// Optional storage keeps older JSON payloads backward-decodable; `nil` has
  /// the same meaning as `false`.
  var colorSpaceContractRequiresReview: Bool? = nil
  /// The external folder origin, or `nil` for an independently imported LUT.
  var linkedFolderOrigin: LinkedFolderOrigin? = nil

  var isLinkedFolderItem: Bool {
    linkedFolderOrigin != nil
  }

  var canDeleteManually: Bool {
    linkedFolderOrigin == nil
  }

  /// Resolves the persisted tags and enforces the renderer's current boundary.
  var colorSpaceContractStatus: LUTColorSpaceContractStatus {
    guard colorSpaceContractRequiresReview != true else {
      return .needsReview
    }
    guard let contract = colorSpaceContract else {
      return .unknown
    }
    guard
      let contentDigest,
      contract.contentDigest == contentDigest
    else {
      return .needsReview
    }
    guard
      let inputID = contract.inputColorSpaceID,
      let outputID = contract.outputColorSpaceID
    else {
      return .unknown
    }
    guard
      let input = ColorSpaceDescriptor.registered(id: inputID),
      let output = ColorSpaceDescriptor.registered(id: outputID)
    else {
      return .needsReview
    }
    guard input.supportsLUTInputEncoding else {
      return .unsupportedInput(input)
    }
    guard output.supportsLUTOutputDecoding else {
      return .unsupportedOutput(output)
    }
    return .ready(
      ResolvedLUTColorSpaceContract(
        inputColorSpace: input,
        outputColorSpace: output
      )
    )
  }

  /// The renderable contract, or `nil` while classification or support is incomplete.
  var resolvedColorSpaceContract: ResolvedLUTColorSpaceContract? {
    guard case .ready(let contract) = colorSpaceContractStatus else {
      return nil
    }
    return contract
  }

  /// Resolves the modes that the interactive Editor can use safely enough to
  /// present, including an explicitly warned compatibility path for Unknown.
  var editorRenderMode: LUTEditorRenderMode? {
    switch colorSpaceContractStatus {
    case .unknown:
      return .unmanaged
    case .ready(let contract):
      return .colorManaged(contract)
    case .needsReview, .unsupportedInput, .unsupportedOutput:
      return nil
    }
  }

  /// Returns the warning shown while this LUT is selectable in the Editor.
  var editorDiagnostic: LUTEditorDiagnostic? {
    switch colorSpaceContractStatus {
    case .unknown:
      return .unknown
    case .ready(let contract):
      guard contract.requiresFinalRec709Transform else { return nil }
      return .finalRec709Transform(
        outputColorSpace: contract.outputColorSpace
      )
    case .needsReview, .unsupportedInput, .unsupportedOutput:
      return nil
    }
  }

  /// Reconciles semantic metadata when linked-folder sync replaces the bytes.
  ///
  /// File Provider fingerprints decide which paths need copying; this method
  /// makes the content digest authoritative once the candidate is app-owned.
  mutating func reconcileColorSpaceContract(afterReplacing previous: LUT) {
    if contentDigest == previous.contentDigest {
      colorSpaceContract = previous.colorSpaceContract
      colorSpaceContractRequiresReview =
        previous.colorSpaceContractRequiresReview
    } else if previous.colorSpaceContract != nil
      || previous.colorSpaceContractRequiresReview == true
    {
      colorSpaceContract = nil
      colorSpaceContractRequiresReview = true
    }
  }
}
