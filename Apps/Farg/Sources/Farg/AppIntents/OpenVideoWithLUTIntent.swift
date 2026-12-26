//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AppIntents
import MuAppRuntime
import Foundation
import UniformTypeIdentifiers

/// Opens a Shortcuts-supplied movie with a complete color-grade configuration.
///
/// The intent runs in the containing app because the requested outcome is an
/// interactive edit. The temporary IntentFile is copied before perform returns.
struct OpenVideoWithColorGradeIntent: AppIntent {

  static let title: LocalizedStringResource = "Open Video with Color Grade"
  static let description = IntentDescription(
    "Open a video in Farg with Video Input, Input strategy, Base LUT, and Look LUT already selected."
  )
  static let supportedModes: IntentModes = .foreground(.immediate)
  static let authenticationPolicy: IntentAuthenticationPolicy =
    .requiresAuthentication

  @Parameter(
    title: "Video",
    description: "The video to open.",
    supportedContentTypes: [.movie],
    inputConnectionBehavior: .connectToPreviousIntentResult
  )
  var video: IntentFile

  @Parameter(
    title: "Video Input",
    description:
      "The CST input for DaVinci Intermediate and No Conversion. Base LUT preserves this selection without applying it.",
    // App Intents metadata extraction requires a literal default here.
    default: "farg.video-input.as-recorded",
    optionsProvider: VideoInputIntentOptionsProvider()
  )
  var videoInputID: String

  @Parameter(
    title: "Input Conversion",
    description:
      "Choose a compatibility bypass, DaVinci Intermediate CST, or Base LUT source-value path.",
    default: .noConversion
  )
  var inputConversion: ColorGradeInputConversionIntentValue

  @Parameter(
    title: "Base LUT",
    description: "An optional LUT used when Input Conversion is Base LUT.",
    optionsProvider: LUTIntentOptionsProvider(collection: .base)
  )
  var baseLUTID: String?

  @Parameter(
    title: "Look LUT",
    description: "An optional creative LUT evaluated after Input Conversion.",
    optionsProvider: LUTIntentOptionsProvider(collection: .look)
  )
  var lookLUTID: String?

  static var parameterSummary: some ParameterSummary {
    Summary(
      "Open \(\.$video) from \(\.$videoInputID) using \(\.$inputConversion), \(\.$baseLUTID), and \(\.$lookLUTID)"
    )
  }

  init() {}

  @MainActor
  func perform() async throws -> some IntentResult {
    let library = try await FargServices.runtime.instance().library
    let sourceInput = try ShortcutVideoInputValue.resolve(videoInputID)
    let baseLUT = try ColorGradeIntentConfiguration.lut(
      id: baseLUTID,
      in: library
    )
    let lookLUT = try ColorGradeIntentConfiguration.lut(
      id: lookLUTID,
      in: library
    )
    _ = try ColorGradePipelinePlan(
      inputConversionMode: inputConversion.pipelineValue,
      baseLUT: baseLUT,
      lookLUT: lookLUT
    )

    let videoURL: URL
    do {
      videoURL = try await ShortcutVideoFileImporter.copyToAppCache(video)
    } catch {
      throw ColorGradeIntentConfigurationError.videoImportFailed(
        error.localizedDescription
      )
    }

    ShortcutVideoImportCenter.shared.submit(
      videoURL: videoURL,
      videoInputColorSpaceID: sourceInput?.id,
      inputConversionMode: inputConversion.pipelineValue,
      baseLUTID: baseLUT?.id,
      lookLUTID: lookLUT?.id
    )
    return .result()
  }
}

/// Moves an ephemeral IntentFile representation into app-owned storage.
nonisolated enum ShortcutVideoFileImporter {

  static func copyToAppCache(_ file: IntentFile) async throws -> URL {
    try await file.withFile(
      contentType: .movie,
      allowOpenInPlace: true
    ) { sourceURL, _ in
      let fileManager = FileManager.default
      let directory = fileManager.urls(
        for: .cachesDirectory,
        in: .userDomainMask
      )[0].appendingPathComponent("ShortcutVideos", isDirectory: true)
      try fileManager.createDirectory(
        at: directory,
        withIntermediateDirectories: true
      )

      let sourceExtension = sourceURL.pathExtension
      let fileExtension = sourceExtension.isEmpty ? "mov" : sourceExtension
      let destination = directory.appendingPathComponent(
        "\(UUID().uuidString).\(fileExtension)"
      )
      try fileManager.copyItem(at: sourceURL, to: destination)
      return destination
    }
  }
}
