import BrightroomParametric
import Testing

@testable import Farg

@Suite("Color Mixer adjustment")
struct ColorMixerAdjustmentTests {

  @Test
  func bandsHaveStableFixedOrder() {
    #expect(
      ColorMixerBand.allCases == [
        .red, .orange, .yellow, .green, .aqua, .blue, .purple, .magenta,
      ])
    #expect(ColorMixerBand.allCases.map(\.rawValue) == Array(0..<8))
  }

  @Test
  func valuesClampOnInitializationAndMutation() {
    var value = ColorMixerBandAdjustment(hue: 101, saturation: -101, luminance: 200)
    #expect(value == ColorMixerBandAdjustment(hue: 100, saturation: -100, luminance: 100))
    value.hue = -1_000
    value.saturation = 1_000
    value.luminance = -1_000
    #expect(value == ColorMixerBandAdjustment(hue: -100, saturation: 100, luminance: -100))
  }

  @Test
  func typedSubscriptMutatesExactlyOneFixedSlot() {
    var adjustment = ColorMixerAdjustment.neutral
    adjustment[.aqua] = ColorMixerBandAdjustment(hue: 25, saturation: 40, luminance: -10)
    #expect(adjustment.isNeutral == false)
    #expect(adjustment.aqua == adjustment[.aqua])
    for band in ColorMixerBand.allCases where band != .aqua {
      #expect(adjustment[band].isNeutral)
    }
  }

  @Test
  func neutralHasNoRenderPlanAndFeatureIsDisabled() {
    #expect(ColorMixerAdjustment.neutral.isNeutral)
    #expect(ColorMixerRenderPlan(adjustment: .neutral) == nil)
    let feature = FargColorMixerFeature(adjustment: .neutral)
    #expect(feature.isEnabled == false)
    #expect(feature.id.rawValue == "farg.color-mixer")
  }

  @Test
  func previewIdentityUsesTheNormalizedRenderParameters() throws {
    var first = ColorMixerAdjustment.neutral
    first.red.hue = 10
    var equivalent = ColorMixerAdjustment.neutral
    equivalent.red.hue = 10.0.nextUp
    var changed = ColorMixerAdjustment.neutral
    changed.red.hue = 11

    let firstIdentity = try #require(
      ColorMixerRenderIdentity(activeAdjustment: first)
    )
    let equivalentIdentity = try #require(
      ColorMixerRenderIdentity(activeAdjustment: equivalent)
    )
    let changedIdentity = try #require(
      ColorMixerRenderIdentity(activeAdjustment: changed)
    )

    #expect(
      ColorMixerRenderIdentity(activeAdjustment: .neutral) == nil
    )
    #expect(firstIdentity.semanticVersion == ColorMixerRenderPlan.semanticVersion)
    #expect(firstIdentity == equivalentIdentity)
    #expect(firstIdentity != changedIdentity)

    let firstRequest = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .colorGrade(role: .look, lutID: "look"),
      libraryRevision: 1,
      exposureEV: 0,
      colorMixerIdentity: firstIdentity
    )
    let changedRequest = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .colorGrade(role: .look, lutID: "look"),
      libraryRevision: 1,
      exposureEV: 0,
      colorMixerIdentity: changedIdentity
    )
    let firstContext = LUTPreviewContextID(
      sourceID: "source",
      libraryRevision: 1,
      colorMixerIdentity: firstIdentity
    )
    let changedContext = LUTPreviewContextID(
      sourceID: "source",
      libraryRevision: 1,
      colorMixerIdentity: changedIdentity
    )

    #expect(firstRequest != changedRequest)
    #expect(firstContext != changedContext)
  }
}
