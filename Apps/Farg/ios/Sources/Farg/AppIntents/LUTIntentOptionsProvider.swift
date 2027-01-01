//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AppIntents
import FargMedia
import MuAppRuntime
import Foundation

/// The Input Conversion choices exposed by both Farg color-grade actions.
nonisolated enum ColorGradeInputConversionIntentValue: String, AppEnum {
  case noConversion
  case daVinciWideGamutIntermediate
  case baseLUT

  static let typeDisplayRepresentation = TypeDisplayRepresentation(
    name: "Input Conversion"
  )

  static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
    .noConversion: "No Conversion",
    .daVinciWideGamutIntermediate:
      "DaVinci Wide Gamut / Intermediate",
    .baseLUT: "Base LUT",
  ]

  /// The production model value consumed by the shared pipeline compiler.
  var pipelineValue: ColorGradeInputConversionMode {
    switch self {
    case .noConversion:
      return .noConversion
    case .daVinciWideGamutIntermediate:
      return .daVinciWideGamutIntermediate
    case .baseLUT:
      return .baseLUT
    }
  }
}

/// Stable sentinel used to display As Recorded as a real default choice.
nonisolated enum ShortcutVideoInputValue {
  static let asRecordedID = "farg.video-input.as-recorded"

  static func resolve(_ id: String) throws -> ColorSpaceDescriptor? {
    if id == asRecordedID {
      return nil
    }
    guard
      let colorSpace = ColorSpaceDescriptor.registered(id: id),
      ColorSpaceDescriptor.lutInputOptions.contains(colorSpace)
    else {
      throw ColorGradeIntentConfigurationError.videoInputUnavailable
    }
    return colorSpace
  }
}

/// Supplies As Recorded and Farg's supported camera inputs to Shortcuts.
nonisolated struct VideoInputIntentOptionsProvider: DynamicOptionsProvider {

  func results() async throws -> IntentItemCollection<String> {
    let items =
      [
        IntentItem(
          ShortcutVideoInputValue.asRecordedID,
          title: "As Recorded",
          subtitle: "Use the video's recorded metadata"
        )
      ]
      + ColorSpaceDescriptor.lutInputOptions.map { colorSpace in
        IntentItem(
          colorSpace.id,
          title: "\(colorSpace.name)",
          subtitle: "CST input for DaVinci Intermediate"
        )
      }
    return IntentItemCollection(sections: [IntentItemSection(items: items)])
  }
}

/// Supplies renderable LUTs from one collection, including Unmanaged contracts.
///
/// Needs Review and unsupported managed boundaries remain excluded because a
/// noninteractive action cannot repair them. The stored parameter is only the
/// stable LUT identifier; item presentation keeps that implementation detail
/// out of the Shortcuts picker.
nonisolated struct LUTIntentOptionsProvider: DynamicOptionsProvider {

  let collection: LUTCollection

  func results() async throws -> IntentItemCollection<String> {
    let library = try await FargServices.runtime.instance().library
    let items = await MainActor.run {
      library.luts(in: collection).compactMap { lut -> IntentItem<String>? in
        guard let renderMode = lut.editorRenderMode else { return nil }
        let format = lut.format == .cube ? "Cube" : "Image"
        let boundary: String
        switch renderMode {
        case .unmanaged:
          boundary = "Unmanaged"
        case .colorManaged(let contract):
          switch (contract.inputColorSpace, contract.outputColorSpace) {
          case (.some(let input), .some(let output)):
            boundary = "\(input.name) → \(output.name)"
          case (.some(let input), .none):
            boundary = "\(input.name) → Unmanaged"
          case (.none, .some(let output)):
            boundary = "Unmanaged → \(output.name)"
          case (.none, .none):
            boundary = "Unmanaged"
          }
        }
        return IntentItem(
          lut.id,
          title: "\(lut.name)",
          subtitle: "\(format) • \(lut.dimension)³ • \(boundary)"
        )
      }
    }
    return IntentItemCollection(sections: [IntentItemSection(items: items)])
  }
}

/// Resolves optional LUT parameters through the same renderability boundary as
/// the Editor.
nonisolated enum ColorGradeIntentConfiguration {

  @MainActor
  static func lut(
    id: String?,
    in library: LUTLibrary
  ) throws -> LUT? {
    guard let id else { return nil }
    guard let lut = library.lut(id: id) else {
      throw ColorGradeIntentConfigurationError.lutUnavailable
    }
    guard lut.editorRenderMode != nil else {
      throw ColorGradeIntentConfigurationError.lutContractNotReady(lut.name)
    }
    return lut
  }
}

/// User-facing failures shared by the background and foreground actions.
nonisolated enum ColorGradeIntentConfigurationError: LocalizedError {
  case videoInputUnavailable
  case lutUnavailable
  case lutContractNotReady(String)
  case videoImportFailed(String)

  var errorDescription: String? {
    switch self {
    case .videoInputUnavailable:
      return "That Video Input is no longer available. Choose another input."
    case .lutUnavailable:
      return "That LUT is no longer available. Choose another LUT."
    case .lutContractNotReady(let name):
      return "Review the managed Input and Output for \(name) in Farg before using it in Shortcuts."
    case .videoImportFailed(let reason):
      return "Farg couldn't import that video. \(reason)"
    }
  }
}
