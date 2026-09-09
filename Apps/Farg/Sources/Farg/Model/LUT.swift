//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// A user-authored color-space contract bound to one exact LUT payload.
///
/// `.cube` and image LUT formats do not carry a standardized declaration of
/// the numeric color spaces they consume and produce. Farg therefore stores
/// stable catalog identifiers beside the app-owned copy and binds managed
/// assignments to its SHA-256 digest. Either identifier may be absent when
/// that boundary is intentionally Unmanaged.
nonisolated struct LUTColorSpaceContract: Hashable, Codable, Sendable {

  /// SHA-256 digest of the exact bytes this contract describes.
  var contentDigest: String

  /// Color-space identifier expected by the LUT, or `nil` for Unmanaged.
  var inputColorSpaceID: String?

  /// Color-space identifier produced by the LUT, or `nil` for Unmanaged.
  var outputColorSpaceID: String?
}

/// A resolved pair of independently managed LUT boundaries.
nonisolated struct ResolvedLUTColorSpaceContract: Hashable, Sendable {

  /// The numeric color space encoded immediately before cube evaluation, or
  /// `nil` when the LUT consumes unmanaged channel values.
  var inputColorSpace: ColorSpaceDescriptor?

  /// The numeric color space interpreted immediately after the cube, or `nil`
  /// when the LUT produces unmanaged channel values.
  var outputColorSpace: ColorSpaceDescriptor?

  /// Whether both numeric boundaries deliberately bypass color management.
  var isEntirelyUnmanaged: Bool {
    inputColorSpace == nil && outputColorSpace == nil
  }

  /// Whether Farg must convert the declared output before Rec.709 delivery.
  var requiresFinalRec709Transform: Bool {
    guard let outputColorSpace else { return false }
    return outputColorSpace != .Standard.rec709Gamma24
  }
}

/// The effective state of a LUT's persisted color-space contract.
nonisolated enum LUTColorSpaceContractStatus: Hashable, Sendable {
  /// Both numeric boundaries deliberately bypass color management.
  case unmanaged
  /// The LUT bytes changed, or a persisted catalog identifier no longer exists.
  case needsReview
  /// The input tag is known but Farg cannot currently encode it.
  case unsupportedInput(ColorSpaceDescriptor)
  /// The output tag is known but Farg cannot decode it for final delivery.
  case unsupportedOutput(ColorSpaceDescriptor)
  /// Every managed boundary is current and supported by the renderer.
  case ready(ResolvedLUTColorSpaceContract)
}

/// The render boundary available to the interactive Editor for one LUT.
///
/// Unmanaged contracts deliberately remain distinct from managed contracts.
/// The Editor keeps them renderable with a visible diagnostic, while stale or
/// unsupported managed contracts stay unavailable until the user reviews them.
nonisolated enum LUTEditorRenderMode: Hashable, Sendable {
  /// Evaluates the LUT without assigning either numeric boundary a color space.
  case unmanaged
  /// Honors every independently managed Input or Output boundary.
  case colorManaged(ResolvedLUTColorSpaceContract)
}

/// A non-blocking color warning for the active LUT in the Editor.
nonisolated enum LUTEditorDiagnostic: Hashable, Sendable {
  /// One or both numeric cube boundaries intentionally bypass color management.
  case unmanaged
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
  /// The management collection, independent of the LUT color-space contract.
  var collection: LUTCollection = .look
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
      return .unmanaged
    }
    guard
      contract.inputColorSpaceID != nil
        || contract.outputColorSpaceID != nil
    else {
      return .unmanaged
    }
    guard
      let contentDigest,
      contract.contentDigest == contentDigest
    else {
      return .needsReview
    }
    let input: ColorSpaceDescriptor?
    if let inputID = contract.inputColorSpaceID {
      guard let resolved = ColorSpaceDescriptor.registered(id: inputID) else {
        return .needsReview
      }
      input = resolved
    } else {
      input = nil
    }
    let output: ColorSpaceDescriptor?
    if let outputID = contract.outputColorSpaceID {
      guard let resolved = ColorSpaceDescriptor.registered(id: outputID) else {
        return .needsReview
      }
      output = resolved
    } else {
      output = nil
    }
    if let input, input.supportsLUTInputEncoding == false {
      return .unsupportedInput(input)
    }
    if let output, output.supportsLUTOutputDecoding == false {
      return .unsupportedOutput(output)
    }
    return .ready(
      ResolvedLUTColorSpaceContract(
        inputColorSpace: input,
        outputColorSpace: output
      )
    )
  }

  /// The renderable managed boundary pair, or `nil` for an entirely Unmanaged,
  /// stale, or unsupported contract.
  var resolvedColorSpaceContract: ResolvedLUTColorSpaceContract? {
    guard case .ready(let contract) = colorSpaceContractStatus else {
      return nil
    }
    return contract
  }

  /// Resolves the modes that the interactive Editor can use safely enough to
  /// present, including explicitly disclosed Unmanaged boundaries.
  var editorRenderMode: LUTEditorRenderMode? {
    switch colorSpaceContractStatus {
    case .unmanaged:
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
    case .unmanaged:
      return .unmanaged
    case .ready(let contract):
      guard
        contract.inputColorSpace != nil,
        contract.outputColorSpace != nil
      else { return .unmanaged }
      guard
        let outputColorSpace = contract.outputColorSpace,
        contract.requiresFinalRec709Transform
      else { return nil }
      return .finalRec709Transform(
        outputColorSpace: outputColorSpace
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
    } else if previous.hasManagedColorSpaceBoundary
      || previous.colorSpaceContractRequiresReview == true
    {
      colorSpaceContract = nil
      colorSpaceContractRequiresReview = true
    } else {
      // Unmanaged declares no byte-specific color-space claim. Replacing the
      // payload therefore keeps the LUT immediately renderable as Unmanaged.
      colorSpaceContract = nil
      colorSpaceContractRequiresReview = false
    }
  }

  /// Whether the persisted contract makes any digest-bound color-space claim.
  private var hasManagedColorSpaceBoundary: Bool {
    guard let colorSpaceContract else { return false }
    return colorSpaceContract.inputColorSpaceID != nil
      || colorSpaceContract.outputColorSpaceID != nil
  }
}

/// Decodes the pre-collection library without guessing a LUT's intended role.
extension LUT {
  private enum CodingKeys: String, CodingKey {
    case id, name, format, dimension, storedFileName, collection
    case contentDigest, colorSpaceContract, colorSpaceContractRequiresReview
    case linkedFolderOrigin
  }

  nonisolated init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(String.self, forKey: .id)
    name = try values.decode(String.self, forKey: .name)
    format = try values.decode(Format.self, forKey: .format)
    dimension = try values.decode(Int.self, forKey: .dimension)
    storedFileName = try values.decode(String.self, forKey: .storedFileName)
    collection = try values.decodeIfPresent(LUTCollection.self, forKey: .collection) ?? .look
    contentDigest = try values.decodeIfPresent(String.self, forKey: .contentDigest)
    colorSpaceContract = try values.decodeIfPresent(
      LUTColorSpaceContract.self, forKey: .colorSpaceContract)
    colorSpaceContractRequiresReview = try values.decodeIfPresent(
      Bool.self, forKey: .colorSpaceContractRequiresReview)
    linkedFolderOrigin = try values.decodeIfPresent(
      LinkedFolderOrigin.self, forKey: .linkedFolderOrigin)
  }
}
