import BrightroomParametric
import BrightroomUI
import CoreGraphics
import Testing

@testable import PhotoEditor

/// How `Adjustment` maps slider values onto the feature's members, for the
/// sliders the app adds to Brightroom's: Tint, Black Point, Texture and
/// Clarity, and Warmth beside Tint.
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

  @Test func `Neutral Warmth keeps the tint, and neutral Tint keeps the temperature`() {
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

  /// A positive Black Point deepens the blacks, which `BlacksFeature` does
  /// with a negative amount.
  @Test func `Black Point stores the negated blacks amount and reads it back`() {
    var feature = Self.plain

    Adjustment.blackPoint.apply(sliderValue: 30, to: &feature)

    #expect(feature.effects.blacks == BlacksFeature(amount: -30))
    #expect(Adjustment.blackPoint.sliderValue(in: feature) == 30)

    Adjustment.blackPoint.apply(sliderValue: -25, to: &feature)

    #expect(feature.effects.blacks == BlacksFeature(amount: 25))
    #expect(Adjustment.blackPoint.sliderValue(in: feature) == -25)

    Adjustment.blackPoint.apply(sliderValue: 0, to: &feature)

    #expect(feature.effects.blacks == nil)
    #expect(Adjustment.blackPoint.sliderValue(in: feature) == 0)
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
  @Test func `Black Point, Texture and Clarity each count as an effect, and custom effects do not`() {
    var blacks = Self.plain
    blacks.effects.blacks = BlacksFeature(amount: -30)
    var clarity = Self.plain
    clarity.effects.clarity = ClarityFeature(amount: 40)
    var texture = Self.plain
    texture.effects.texture = TextureFeature(amount: 20)
    var custom = Self.plain
    custom.effects.custom = [AnyImageEffect(ExposureFeature(ev: 1))]

    #expect(Self.plain.hasAnyEffect == false)
    #expect(blacks.hasAnyEffect)
    #expect(clarity.hasAnyEffect)
    #expect(texture.hasAnyEffect)
    #expect(custom.hasAnyEffect == false)
  }
}
