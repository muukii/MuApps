//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AVFoundation
import AppIntents
import BrightroomParametric
import FargMotionBlur
import Foundation
import UniformTypeIdentifiers

/// Renders a Shortcuts-supplied movie through Farg's fixed color-grade path.
///
/// The action runs in the background and reports boundary warnings only after
/// the render. iOS 27 builds automatically adopt the extended GPU-capable
/// runtime; iOS 26 remains subject to the regular background runtime limit.
struct ApplyColorGradeToVideoIntent: ProgressReportingIntent {

  static let title: LocalizedStringResource = "Apply Color Grade to Video"
  static let description = IntentDescription(
    "Render a video with Farg's Video Input, Input strategy, Base LUT, and Look LUT pipeline."
  )
  static let supportedModes: IntentModes = .background
  static let authenticationPolicy: IntentAuthenticationPolicy =
    .requiresAuthentication

  @Parameter(
    title: "Video",
    description: "The video to render.",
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
      "Apply color grade to \(\.$video) from \(\.$videoInputID) using \(\.$inputConversion), \(\.$baseLUTID), and \(\.$lookLUTID)"
    )
  }

  init() {}

  @MainActor
  func perform() async throws
    -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog
  {
    let library = LUTLibrary()
    let sourceInput = try ShortcutVideoInputValue.resolve(videoInputID)
    let baseLUT = try ColorGradeIntentConfiguration.lut(
      id: baseLUTID,
      in: library
    )
    let lookLUT = try ColorGradeIntentConfiguration.lut(
      id: lookLUTID,
      in: library
    )
    let colorGradePlan = try ColorGradePipelinePlan(
      inputConversionMode: inputConversion.pipelineValue,
      baseLUT: baseLUT,
      lookLUT: lookLUT
    )

    let inputURL: URL
    do {
      inputURL = try await ShortcutVideoFileImporter.copyToAppCache(video)
    } catch {
      throw ColorGradeIntentConfigurationError.videoImportFailed(
        error.localizedDescription
      )
    }

    if sourceInput == nil && colorGradePlan.isActive == false {
      progress.totalUnitCount = 100
      progress.completedUnitCount = 100
      var output = IntentFile(
        fileURL: inputURL,
        filename: inputURL.lastPathComponent,
        type: .movie
      )
      output.removedOnCompletion = true
      return .result(
        value: output,
        dialog:
          "No color grade was active, so Farg returned the original video without recompressing it."
      )
    }
    defer { try? FileManager.default.removeItem(at: inputURL) }

    var features: [MainFeature] = []
    let usesInputColorTransform: Bool = {
      switch colorGradePlan.inputConversionMode {
      case .baseLUT:
        return false
      case .noConversion, .daVinciWideGamutIntermediate:
        return sourceInput?.cameraLogSpecification != nil
      }
    }()
    let effectiveSourceInput = usesInputColorTransform ? sourceInput : nil
    if let effectiveSourceInput {
      features.append(
        .effect(CameraLogDecodeFeature(inputColorSpace: effectiveSourceInput))
      )
    }
    if colorGradePlan.isActive {
      let baseFeature = try materializedFeature(
        role: .base,
        plan: colorGradePlan,
        library: library
      )
      let lookFeature = try materializedFeature(
        role: .look,
        plan: colorGradePlan,
        library: library
      )
      features.append(
        .effect(
          ColorGradePipelineFeature(
            plan: colorGradePlan,
            baseLUT: baseFeature,
            lookLUT: lookFeature
          )
        )
      )
    }
    let document = EditingDocument(mainTree: MainTree(features: features))
    let asset = AVURLAsset(url: inputURL)
    let colorInfo = await VideoColorInfo.resolve(from: asset)
    let outputURL = try ShortcutVideoRenderOutput.makeURL()
    let progressHandle = IntentProgressHandle(progress)
    let render: @Sendable () async throws -> Void = {
      try await VideoRenderResourceGate.shared.withPermit {
        try await ParametricVideoExporter().export(
          asset: asset,
          recipe: FargVideoRenderRecipe(
            document: document,
            motionBlur: .disabled,
            outputColorSpace: .rec709,
            lutInputColorSpace: effectiveSourceInput,
            colorGradePipeline: colorGradePlan,
            usesInputColorTransform: usesInputColorTransform
          ),
          colorInfo: colorInfo,
          to: outputURL,
          onProgress: { fraction in
            progressHandle.update(fraction)
          }
        )
      }
    }

    do {
      #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
          try await performBackgroundTask(
            options: .requiresGPU,
            operation: render
          )
        } else {
          try await render()
        }
      #else
        try await render()
      #endif
    } catch {
      try? FileManager.default.removeItem(at: outputURL)
      throw error
    }

    progressHandle.update(1)
    var output = IntentFile(
      fileURL: outputURL,
      filename: "Farg.mov",
      type: .quickTimeMovie
    )
    output.removedOnCompletion = true
    return .result(
      value: output,
      dialog: completionDialog(for: colorGradePlan)
    )
  }

  @MainActor
  private func materializedFeature(
    role: ColorGradeLUTRole,
    plan: ColorGradePipelinePlan,
    library: LUTLibrary
  ) throws -> ColorCubeFeature? {
    guard plan.operations.contains(.applyLUT(role)) else { return nil }
    let lut: LUT?
    switch role {
    case .base:
      lut = plan.baseLUT
    case .look:
      lut = plan.lookLUT
    }
    guard let lut else {
      throw ColorGradeIntentConfigurationError.lutUnavailable
    }
    return try library.feature(for: lut, amount: 1)
  }

  private nonisolated func completionDialog(
    for plan: ColorGradePipelinePlan
  ) -> IntentDialog {
    let unmanagedCount = plan.diagnostics.count { diagnostic in
      switch diagnostic {
      case .unmanagedHandoff, .unmanagedOutputToDelivery:
        return true
      case .managedBridge, .managedOutputToDelivery:
        return false
      }
    }
    let managedConversionCount = plan.diagnostics.count { diagnostic in
      switch diagnostic {
      case .managedBridge, .managedOutputToDelivery:
        return true
      case .unmanagedHandoff, .unmanagedOutputToDelivery:
        return false
      }
    }
    switch (unmanagedCount, managedConversionCount) {
    case (0, 0):
      return "Color grade applied."
    case (let unmanaged, 0):
      return
        "Color grade applied with \(unmanaged) Unmanaged handoff(s). Farg passed numeric RGB values without inferring a color space."
    case (0, let conversions):
      return
        "Color grade applied with \(conversions) managed conversion(s) through linear Display P3 before Rec.709 delivery."
    case (let unmanaged, let conversions):
      return
        "Color grade applied with \(unmanaged) Unmanaged handoff(s) and \(conversions) managed conversion(s)."
    }
  }
}

#if compiler(>=6.4)
  @available(iOS 27.0, *)
  extension ApplyColorGradeToVideoIntent: LongRunningIntent, CancellableIntent {}
#endif

/// Creates unique result files whose lifetime is handed to Shortcuts.
private nonisolated enum ShortcutVideoRenderOutput {

  static func makeURL() throws -> URL {
    let directory = FileManager.default.urls(
      for: .cachesDirectory,
      in: .userDomainMask
    )[0].appendingPathComponent("ShortcutRenders", isDirectory: true)
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    return directory.appendingPathComponent("Farg-\(UUID().uuidString).mov")
  }
}

/// Bridges the exporter's Sendable progress callback to App Intents progress.
private nonisolated final class IntentProgressHandle: @unchecked Sendable {

  private let lock = NSLock()
  private let progress: Progress
  private var lastCompletedUnitCount: Int64 = 0

  init(_ progress: Progress) {
    self.progress = progress
    progress.totalUnitCount = 100
    progress.localizedDescription = "Applying Color Grade"
  }

  func update(_ fraction: Double) {
    let completedUnitCount = Int64(
      (min(max(fraction, 0), 1) * 100).rounded(.down)
    )
    lock.lock()
    defer { lock.unlock() }
    guard completedUnitCount >= lastCompletedUnitCount else { return }
    lastCompletedUnitCount = completedUnitCount
    progress.completedUnitCount = completedUnitCount
    progress.localizedAdditionalDescription = "\(completedUnitCount)% complete"
  }
}
