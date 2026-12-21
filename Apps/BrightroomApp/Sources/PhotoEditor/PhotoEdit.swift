//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import CoreImage

/// What the editor reads from and writes to a document: its feature and, for
/// a RAW photo, its RAW development, which Brightroom applies to the RAW
/// before the feature.
///
/// The controls edit the feature, except Exposure on a RAW photo, which edits
/// the development's exposure (`Adjustment.apply(sliderValue:to:)`). It holds
/// what `ImageEditorDocument.Snapshot` holds, as a value the editor can
/// change: a snapshot's development changes only through its throwing
/// initializer.
struct PhotoEdit: Equatable {

  var feature: ImageEditorFeature

  /// The development of a RAW photo; nil for a bitmap, which has none.
  var rawDevelopment: RAWDevelopment?

  /// Whether anything Revert to Original removes or returns is set: an effect
  /// of the feature (`ImageEditorFeature.hasAnyEffect`), or a development
  /// other than the shooting settings. The crop is compared apart.
  var hasAnyEffect: Bool {
    feature.hasAnyEffect || rawDevelopment.map { $0 != RAWDevelopment() } == true
  }

  /// The id of the filter that `feature(forPixelsDevelopedWith:)` puts in
  /// place of the preset, which only the canvas, the histogram and the gray
  /// point see.
  static let pendingDevelopmentFilterID = "app.muukii.brightroom.pending-development"

  /// The feature to draw over pixels developed with `development`: this
  /// edit's feature, with the exposure this edit's development has beyond
  /// `development`'s applied first, where the development applies it.
  ///
  /// Brightroom develops the RAW again only for a development the loader is
  /// asked for, at full resolution, and the editor asks only for the
  /// document's (`PreviewSourceLoader.load(rawDevelopment:)`). So a drag of
  /// Exposure on a RAW photo, and the photo after a write until its pixels
  /// are developed again, show this approximation over the developed pixels:
  /// a linear exposure (`LinearExposureFeature`) before the preset and every
  /// adjustment. The effects start with the preset, so it goes in a filter
  /// in place of the preset, ahead of the photo's own. It matches the
  /// development of a demosaiced RAW, such as Apple ProRAW, whose exposure
  /// scales the developed pixels; a camera's sensor data is exposed before
  /// its tone curve and can recover highlights, so its development differs.
  /// The development's white balance, which the editor never writes, is not
  /// approximated.
  func feature(forPixelsDevelopedWith development: RAWDevelopment?) -> ImageEditorFeature {
    guard
      let rawDevelopment,
      let development,
      rawDevelopment.exposureEV != development.exposureEV
    else {
      return feature
    }
    let exposure = LinearExposureFeature(ev: Double(rawDevelopment.exposureEV - development.exposureEV))
    var feature = feature
    feature.effects.preset = FilterFeature(
      name: "Pending development",
      id: Self.pendingDevelopmentFilterID,
      effects: [AnyImageEffect(exposure)] + (feature.effects.preset.map { [AnyImageEffect($0)] } ?? [])
    )
    return feature
  }
}

/// Core Image's exposure, which in the canvas's linear working space scales
/// every tone by 2^`ev`, as the RAW development of a demosaiced RAW applies
/// its exposure (`PhotoEdit.feature(forPixelsDevelopedWith:)`).
///
/// A type of the app's own, so the editor's calculations, which replace
/// `ExposureFeature`'s with GradingKit's eased exposure, leave it as it is.
struct LinearExposureFeature: ImageEffect, Equatable {

  /// The exposure change in stops; 0 leaves the image as it is.
  var ev: Double

  func apply(to image: CIImage, context: FeatureEvaluationContext) throws -> CIImage {
    guard ev != 0 else {
      return image
    }
    return image
      .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: ev])
      .cropped(to: image.extent)
  }
}

extension EditingDocument where Content == ImageEditorFeature {

  /// The document's feature and RAW development. Setting it sets both: the
  /// edit of a bitmap has no development, and that of a RAW photo has one.
  var edit: PhotoEdit {
    get {
      PhotoEdit(feature: feature, rawDevelopment: rawDevelopment)
    }
    set {
      feature = newValue.feature
      if let development = newValue.rawDevelopment {
        // Never throws: the editor writes a RAW document's own development,
        // with an exposure from a slider's range, or `RAWDevelopment()`.
        try! setRAWDevelopment(development)
      }
    }
  }
}
