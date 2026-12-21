//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import CoreGraphics

/// The document operations of the editor's controls.
///
/// They change `feature`, and Revert a RAW photo's development too
/// (`revertEdit`); `EditorSession` commits once per write.
extension EditingDocument where Content == ImageEditorFeature {

  /// Selects a filter preset, or clears it with nil.
  ///
  /// Selecting the preset that is already selected changes nothing, so the
  /// feature keeps the selected preset's value.
  mutating func selectFilterPreset(_ preset: FilterFeature?) {
    guard feature.effects.preset?.id != preset?.id else {
      return
    }
    feature.effects.preset = preset
  }

  /// The crop Revert to Original returns to: the whole image, level and
  /// unturned.
  var wholeImageCrop: CropFeature {
    CropFeature(
      topLeftRect: CGRect(origin: .zero, size: source.pixelSize),
      imageSize: source.pixelSize
    )
  }

  /// Whether the final crop selects other pixels than `wholeImageCrop`, or
  /// turns or straightens them.
  var hasCropChanges: Bool {
    feature.crop.isPixelEquivalent(to: wholeImageCrop, imageSize: source.pixelSize) == false
  }

  /// What Revert to Original writes: no filter, adjustments, painted blur or
  /// vignette, and the whole image, level and unturned. `effects.custom`
  /// stays, because no control edits it, so none could put it back. A crop
  /// that already selects the whole image (`hasCropChanges` is false) is kept
  /// as it is, so Revert writes no crop the canvas draws the same.
  var revertFeature: ImageEditorFeature {
    let crop = if hasCropChanges { wholeImageCrop } else { feature.crop }
    return ImageEditorFeature(effects: .init(custom: feature.effects.custom), crop: crop)
  }

  /// What Revert to Original writes: `revertFeature`, and for a RAW photo the
  /// development of its shooting settings, `RAWDevelopment()`.
  var revertEdit: PhotoEdit {
    PhotoEdit(feature: revertFeature, rawDevelopment: rawDevelopment.map { _ in RAWDevelopment() })
  }
}

extension ImageEditorFeature {

  /// Whether a global effect the editor edits, the painted blur, or the
  /// vignette is set: everything but the crop that Revert to Original
  /// removes. `effects.custom`, which Revert keeps, does not count.
  var hasAnyEffect: Bool {
    effects != .init(custom: effects.custom) || localBlur != nil || vignette != nil
  }
}
