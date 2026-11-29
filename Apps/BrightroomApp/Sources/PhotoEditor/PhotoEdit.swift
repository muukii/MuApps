//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomParametric
import BrightroomUI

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

  /// The feature to draw over pixels developed with `development`: this
  /// edit's feature, with the exposure this edit's development has beyond
  /// `development`'s added as an exposure after development.
  ///
  /// Brightroom develops the RAW again only for a development the loader is
  /// asked for, at full resolution, and the editor asks only for the
  /// document's (`PreviewSourceLoader.load(rawDevelopment:)`). So a drag of
  /// Exposure on a RAW photo, and the photo after a write until its pixels
  /// are developed again, show this approximation, rendered with the editor's
  /// calculations over the developed pixels. The developed result can differ:
  /// GradingKit eases a positive exposure into the highlights where the
  /// development can clip them, and the development of a camera's sensor
  /// data can recover highlights that a negative exposure after it cannot.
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
    var feature = feature
    let ev = (feature.effects.exposure?.ev ?? 0) + Double(rawDevelopment.exposureEV - development.exposureEV)
    feature.effects.exposure = ExposureFeature(ev: ev)
    return feature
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
