//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import SwiftUI
import ToneCurveCore

/// Displays one lazily rendered LUT result for a fixed source still.
struct LUTPreviewImageView: View {

  let source: LUTPreviewSourceImage?
  let lut: LUT?
  let library: LUTLibrary
  let whiteBalance: WhiteBalanceAdjustment
  let exposure: ExposureAdjustment
  let toneCurve: ToneCurveEditorValue
  let lutInputColorSpace: ColorSpaceDescriptor?
  let unknownContractRendering: LUTPreviewUnknownContractRendering
  @Environment(LUTPreviewModelStore.self) private var previewModels

  init(
    source: LUTPreviewSourceImage?,
    lut: LUT?,
    library: LUTLibrary,
    whiteBalance: WhiteBalanceAdjustment = .neutral,
    exposure: ExposureAdjustment = .neutral,
    toneCurve: ToneCurveEditorValue = .neutral,
    lutInputColorSpace: ColorSpaceDescriptor? = nil,
    unknownContractRendering: LUTPreviewUnknownContractRendering =
      .editorCompatibility
  ) {
    self.source = source
    self.lut = lut
    self.library = library
    self.whiteBalance = whiteBalance
    self.exposure = exposure
    self.toneCurve = toneCurve
    self.lutInputColorSpace = lutInputColorSpace
    self.unknownContractRendering = unknownContractRendering
  }

  var body: some View {

    Color.clear.overlay {
      ZStack {

        if let renderedImage = previewModel.image(for: requestID) {
          Image(decorative: renderedImage, scale: 1)
            .resizable()
            .aspectRatio(contentMode: .fill)
        } else if let source,
          lut == nil,
          whiteBalance.isNeutral,
          exposure.isNeutral,
          toneCurveIdentity == nil
        {
          Image(decorative: source.image, scale: 1)
            .resizable()
            .aspectRatio(contentMode: .fill)
        } else if source == nil {
          Image(systemName: "photo")
            .font(.title2)
            .foregroundStyle(.tertiary)
        } else if previewModel.didFail(requestID: requestID) {
          Image(systemName: "exclamationmark.triangle")
            .font(.title3)
            .foregroundStyle(.secondary)
        } else {
          ProgressView()
            .controlSize(.small)
        }

      }
    }
    .background(content: {
      Color.secondary.opacity(0.12)
    })
    .clipped()
    .task(id: taskID) {
      await requestPreview()
    }
    .onDisappear {
      previewModel.disappear()
    }
  }

  private var requestID: LUTPreviewRequestID {
    LUTPreviewRequestID(
      sourceID: source?.id ?? "missing-source",
      itemID: itemID,
      libraryRevision: library.revision,
      exposureEV: exposure.ev,
      whiteBalanceTemperature: whiteBalance.temperature,
      whiteBalanceTint: whiteBalance.tint,
      toneCurveIdentity: toneCurveIdentity,
      lutInputColorSpace: effectiveLUTInputColorSpace,
      unknownContractRendering: unknownContractRendering
    )
  }

  /// Uses a caller-owned video input before a Camera Log input on a sample.
  ///
  /// Editor video frames continue to provide their interpretation explicitly;
  /// imported Settings samples may carry a Camera Log override. A sample without
  /// one remains Unknown while normal image metadata stays decoder-owned.
  private var effectiveLUTInputColorSpace: ColorSpaceDescriptor? {
    lutInputColorSpace ?? source?.inputColorSpace
  }

  private var taskID: LUTPreviewViewTaskID {
    LUTPreviewViewTaskID(
      requestID: requestID,
      modelID: ObjectIdentifier(previewModel)
    )
  }

  private var itemID: LUTPreviewItemID {
    lut.map { .lut($0.id) } ?? .original
  }

  /// The cheap coordinate-only identity used by lifecycle and cache decisions.
  private var toneCurveIdentity: ToneCurveRenderIdentity? {
    ToneCurveRenderIdentity(activeValue: toneCurve)
  }

  private var previewModel: LUTPreviewModel {
    previewModels.model(for: itemID)
  }

  private func requestPreview() async {
    guard let source else { return }
    guard
      lut != nil
        || whiteBalance.isNeutral == false
        || exposure.isNeutral == false
        || toneCurveIdentity != nil
        || effectiveLUTInputColorSpace?.cameraLogSpecification != nil
    else {
      return
    }

    // A short cancellation window prevents slider ticks from starting a full
    // visible-cell rerender before the authored adjustment settles.
    do {
      try await Task.sleep(for: .milliseconds(120))
    } catch {
      return
    }
    guard Task.isCancelled == false else { return }

    do {
      let recipe: LUTPreviewRecipe?
      if let lut {
        recipe = try library.previewRecipe(
          for: lut,
          unknownContractRendering: unknownContractRendering
        )
      } else {
        recipe = nil
      }
      previewModel.appear(
        requestID: requestID,
        source: source,
        recipe: recipe,
        whiteBalance: whiteBalance,
        exposure: exposure,
        toneCurve: toneCurve,
        lutInputColorSpace: effectiveLUTInputColorSpace
      )
    } catch {
      previewModel.fail(requestID: requestID)
    }
  }
}

/// Restarts cell lifecycle work if catalog synchronization replaces its model.
private struct LUTPreviewViewTaskID: Hashable {

  var requestID: LUTPreviewRequestID
  var modelID: ObjectIdentifier
}

#Preview {
  LUTPreviewImageView(
    source: LUTPreviewSampleLibrary.makePreviewSource(),
    lut: nil,
    library: LUTLibrary()
  )
  .environment(LUTPreviewModelStore())
  .padding(50)
}
