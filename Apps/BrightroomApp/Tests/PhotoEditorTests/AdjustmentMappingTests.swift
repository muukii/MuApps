import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import CoreGraphics
import Testing

@testable import PhotoEditor

/// How `Adjustment` maps slider values onto the feature's members, for the
/// sliders the app adds to Brightroom's: Tint, Whites, Blacks, Vibrance,
/// Texture, Clarity and Dehaze, and Temp beside Tint; and onto a RAW photo's
/// development, for Exposure.
struct AdjustmentMappingTests {

  private static let imageSize = CGSize(width: 40, height: 20)

  /// A feature without values, over the whole image.
  private static var plain: ImageEditorFeature {
    ImageEditorFeature(crop: CropFeature(topLeftRect: CGRect(origin: .zero, size: imageSize), imageSize: imageSize))
  }

  @Test func `Tint writes the white balance tint and reads it back`() {
    var feature = Self.plain

    Adjustment.tint.apply(sliderValue: 30, to: &feature)

    #expect(feature.effects.whiteBalance == WhiteBalanceFeature(temperature: 0, tint: 30))
    #expect(Adjustment.tint.sliderValue(in: feature) == 30)
    #expect(Adjustment.warmth.sliderValue(in: feature) == 0)

    Adjustment.tint.apply(sliderValue: -45, to: &feature)

    #expect(feature.effects.whiteBalance == WhiteBalanceFeature(temperature: 0, tint: -45))
    #expect(Adjustment.tint.sliderValue(in: feature) == -45)
  }

  @Test func `Neutral Temp keeps the tint, and neutral Tint keeps the temperature`() {
    let balance = WhiteBalanceFeature(temperature: 900, tint: 12)
    var feature = Self.plain

    feature.effects.whiteBalance = balance
    Adjustment.warmth.apply(sliderValue: 0, to: &feature)
    #expect(feature.effects.whiteBalance == WhiteBalanceFeature(temperature: 0, tint: 12))
    #expect(Adjustment.tint.sliderValue(in: feature) == 12)

    feature.effects.whiteBalance = balance
    Adjustment.tint.apply(sliderValue: 0, to: &feature)
    #expect(feature.effects.whiteBalance == WhiteBalanceFeature(temperature: 900, tint: 0))
    #expect(Adjustment.warmth.sliderValue(in: feature) == 30)
  }

  @Test func `White balance is removed once temperature and tint are both neutral`() {
    var feature = Self.plain
    Adjustment.warmth.apply(sliderValue: 20, to: &feature)
    Adjustment.tint.apply(sliderValue: -40, to: &feature)
    #expect(feature.effects.whiteBalance == WhiteBalanceFeature(temperature: 600, tint: -40))

    Adjustment.warmth.apply(sliderValue: 0, to: &feature)
    #expect(feature.effects.whiteBalance == WhiteBalanceFeature(temperature: 0, tint: -40))

    // Values under half a step are neutral.
    Adjustment.tint.apply(sliderValue: 0.4, to: &feature)
    #expect(feature.effects.whiteBalance == nil)
    #expect(feature == Self.plain)
  }

  /// A positive Blacks lifts the blacks, as in Lightroom and as
  /// `BlacksFeature` does with a positive amount.
  @Test func `Blacks writes its amount one to one, with its own sign, and reads it back`() {
    var feature = Self.plain

    Adjustment.blacks.apply(sliderValue: 30, to: &feature)

    #expect(feature.effects.blacks == BlacksFeature(amount: 30))
    #expect(Adjustment.blacks.sliderValue(in: feature) == 30)

    Adjustment.blacks.apply(sliderValue: -25, to: &feature)

    #expect(feature.effects.blacks == BlacksFeature(amount: -25))
    #expect(Adjustment.blacks.sliderValue(in: feature) == -25)

    // An amount authored elsewhere reads back as it is.
    feature.effects.blacks = BlacksFeature(amount: -100)
    #expect(Adjustment.blacks.sliderValue(in: feature) == -100)

    Adjustment.blacks.apply(sliderValue: 0, to: &feature)

    #expect(feature.effects.blacks == nil)
    #expect(Adjustment.blacks.sliderValue(in: feature) == 0)
    #expect(feature == Self.plain)
  }

  @Test func `Whites, Vibrance and Dehaze write their amounts one to one, read them back, and are removed at neutral`() {
    var feature = Self.plain

    Adjustment.whites.apply(sliderValue: 40, to: &feature)
    Adjustment.vibrance.apply(sliderValue: -35, to: &feature)
    Adjustment.dehaze.apply(sliderValue: 100, to: &feature)

    #expect(feature.effects.whites == WhitesFeature(amount: 40))
    #expect(feature.effects.vibrance == VibranceFeature(amount: -35))
    #expect(feature.effects.dehaze == DehazeFeature(amount: 100))
    #expect(Adjustment.whites.sliderValue(in: feature) == 40)
    #expect(Adjustment.vibrance.sliderValue(in: feature) == -35)
    #expect(Adjustment.dehaze.sliderValue(in: feature) == 100)

    // Values past the slider's ends clamp to them.
    Adjustment.whites.apply(sliderValue: -140, to: &feature)
    #expect(feature.effects.whites == WhitesFeature(amount: -100))
    #expect(Adjustment.whites.sliderValue(in: feature) == -100)

    // Each writes only its own member.
    var others = feature
    others.effects.whites = nil
    others.effects.vibrance = nil
    others.effects.dehaze = nil
    #expect(others == Self.plain)

    Adjustment.whites.apply(sliderValue: 0, to: &feature)
    Adjustment.vibrance.apply(sliderValue: 0.4, to: &feature)
    Adjustment.dehaze.apply(sliderValue: 0, to: &feature)

    #expect(feature.effects.whites == nil)
    #expect(feature.effects.vibrance == nil)
    #expect(feature.effects.dehaze == nil)
    #expect(feature == Self.plain)
  }

  @Test func `Texture and Clarity write their amounts one to one and are removed at neutral`() {
    var feature = Self.plain

    Adjustment.texture.apply(sliderValue: 25, to: &feature)
    Adjustment.clarity.apply(sliderValue: -60, to: &feature)

    #expect(feature.effects.texture == TextureFeature(amount: 25))
    #expect(feature.effects.clarity == ClarityFeature(amount: -60))
    #expect(Adjustment.texture.sliderValue(in: feature) == 25)
    #expect(Adjustment.clarity.sliderValue(in: feature) == -60)

    Adjustment.texture.apply(sliderValue: 0, to: &feature)
    Adjustment.clarity.apply(sliderValue: 0, to: &feature)

    #expect(feature.effects.texture == nil)
    #expect(feature.effects.clarity == nil)
    #expect(feature == Self.plain)
  }

  /// Revert to Original removes them, so the editor counts them as effects,
  /// and the custom effects it keeps do not count.
  @Test func `The app's sliders' members each count as an effect, and custom effects do not`() {
    let parameters: [Adjustment] = [.whites, .blacks, .tint, .vibrance, .texture, .clarity, .dehaze]
    for parameter in parameters {
      var feature = Self.plain
      parameter.apply(sliderValue: 30, to: &feature)
      #expect(feature != Self.plain, "\(parameter) wrote nothing.")
      #expect(feature.hasAnyEffect, "\(parameter)")
    }

    var custom = Self.plain
    custom.effects.custom = [AnyImageEffect(ExposureFeature(ev: 1))]

    #expect(Self.plain.hasAnyEffect == false)
    #expect(custom.hasAnyEffect == false)
  }

  // MARK: - RAW

  /// A RAW photo's edit without values: the shooting settings.
  private static var raw: PhotoEdit {
    PhotoEdit(feature: plain, rawDevelopment: RAWDevelopment())
  }

  @Test func `Exposure on a RAW photo writes its development's exposure on the slider's scale and reads it back`() {
    var edit = Self.raw

    Adjustment.exposure.apply(sliderValue: 50, to: &edit)
    #expect(edit.rawDevelopment == RAWDevelopment(exposureEV: 0.9))
    #expect(edit.feature == Self.plain, "No exposure effect is written.")
    #expect(Adjustment.exposure.sliderValue(in: edit) == 50)

    Adjustment.exposure.apply(sliderValue: 100, to: &edit)
    #expect(edit.rawDevelopment?.exposureEV == 1.8, "The slider's end is 1.8 EV, as on a bitmap.")

    // Values past the slider's ends clamp to them.
    Adjustment.exposure.apply(sliderValue: -140, to: &edit)
    #expect(edit.rawDevelopment?.exposureEV == -1.8)
    #expect(Adjustment.exposure.sliderValue(in: edit) == -100)

    // Values under half a step are neutral: the shooting settings' exposure.
    Adjustment.exposure.apply(sliderValue: 0.4, to: &edit)
    #expect(edit == Self.raw)

    // The development's white balance stays.
    let balance = RAWDevelopment.WhiteBalance.temperatureTint(kelvin: 5600, tint: 4)
    var balanced = PhotoEdit(feature: Self.plain, rawDevelopment: RAWDevelopment(whiteBalance: balance))
    Adjustment.exposure.apply(sliderValue: -50, to: &balanced)
    #expect(balanced.rawDevelopment == RAWDevelopment(whiteBalance: balance, exposureEV: -0.9))
  }

  /// RAW development has white balance and exposure only, so the Light
  /// card's other rows, and every other control, stay effects after it.
  @Test func `On a RAW photo every other slider writes the feature as on a bitmap`() {
    for parameter in Adjustment.allCases where parameter != .exposure && parameter.sliderRange != nil {
      var edit = Self.raw
      var feature = Self.plain
      parameter.apply(sliderValue: 40, to: &edit)
      parameter.apply(sliderValue: 40, to: &feature)

      #expect(edit == PhotoEdit(feature: feature, rawDevelopment: RAWDevelopment()), "\(parameter)")
      #expect(parameter.sliderValue(in: edit) == 40, "\(parameter)")
    }
  }

  @Test func `Exposure on a bitmap writes the exposure effect, as before`() {
    var edit = PhotoEdit(feature: Self.plain)
    var feature = Self.plain

    Adjustment.exposure.apply(sliderValue: 50, to: &edit)
    Adjustment.exposure.apply(sliderValue: 50, to: &feature)

    #expect(edit == PhotoEdit(feature: feature))
    #expect(edit.feature.effects.exposure == ExposureFeature(ev: 0.9))
    #expect(Adjustment.exposure.sliderValue(in: edit) == 50)
  }

  /// Revert to Original returns the development to the shooting settings,
  /// so the editor counts any other development as something to revert.
  @Test func `A RAW development other than the shooting settings is something to revert`() {
    #expect(Self.raw.hasAnyEffect == false)
    #expect(PhotoEdit(feature: Self.plain, rawDevelopment: RAWDevelopment(exposureEV: 0.5)).hasAnyEffect)
    #expect(
      PhotoEdit(feature: Self.plain, rawDevelopment: RAWDevelopment(whiteBalance: .temperatureTint(kelvin: 4000, tint: 0)))
        .hasAnyEffect
    )
    #expect(PhotoEdit(feature: Self.plain).hasAnyEffect == false)
  }

  /// While a RAW photo's pixels are developed with another exposure than its
  /// edit's, the difference is drawn first, where the development applies
  /// it: a linear exposure in a filter in place of the preset, ahead of the
  /// photo's own preset and every adjustment.
  @Test func `The feature over pixels of another development applies the exposure they lack first`() {
    let edit = PhotoEdit(feature: Self.plain, rawDevelopment: RAWDevelopment(exposureEV: 0.9))

    #expect(edit.feature(forPixelsDevelopedWith: RAWDevelopment(exposureEV: 0.9)) == Self.plain)
    var lacking = edit.feature(forPixelsDevelopedWith: RAWDevelopment())
    #expect(lacking.effects.preset?.id == PhotoEdit.pendingDevelopmentFilterID)
    #expect(lacking.effects.preset?.effects == [AnyImageEffect(LinearExposureFeature(ev: Double(Float(0.9))))])
    lacking.effects.preset = nil
    #expect(lacking == Self.plain, "Nothing but the filter changes.")
    #expect(
      edit.feature(forPixelsDevelopedWith: RAWDevelopment(exposureEV: 1.4)).pendingDevelopmentExposure
        == Double(Float(0.9) - Float(1.4))
    )

    // The photo's preset follows the exposure, and an exposure effect the
    // document has stays an effect after the preset.
    var styled = edit
    let preset = FilterFeature(name: "Warm", id: "warm", effects: [AnyImageEffect(WhiteBalanceFeature(temperature: 1200))])
    styled.feature.effects.preset = preset
    styled.feature.effects.exposure = ExposureFeature(ev: 0.25)
    let styledLacking = styled.feature(forPixelsDevelopedWith: RAWDevelopment())
    #expect(
      styledLacking.effects.preset?.effects
        == [AnyImageEffect(LinearExposureFeature(ev: Double(Float(0.9)))), AnyImageEffect(preset)]
    )
    #expect(styledLacking.effects.exposure == ExposureFeature(ev: 0.25))

    // A bitmap has no development to approximate.
    #expect(PhotoEdit(feature: Self.plain).feature(forPixelsDevelopedWith: nil) == Self.plain)
  }
}

extension ImageEditorFeature {

  /// The exposure, in stops, that `PhotoEdit.feature(forPixelsDevelopedWith:)`
  /// applies before the effects for pixels of another development; nil when
  /// it applies none.
  var pendingDevelopmentExposure: Double? {
    guard effects.preset?.id == PhotoEdit.pendingDevelopmentFilterID else {
      return nil
    }
    return (effects.preset?.effects.first?.base as? LinearExposureFeature)?.ev
  }
}
