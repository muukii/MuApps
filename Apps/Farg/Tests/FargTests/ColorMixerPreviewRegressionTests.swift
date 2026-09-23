import BrightroomParametric
import Testing

@testable import Farg

@Suite("Color Mixer preview cache")
struct ColorMixerPreviewRegressionTests {

  @Test
  func authoredChangesInvalidateBothPreviewCacheKeys() throws {
    var first = ColorMixerAdjustment.neutral
    first.red.hue = 10
    var changed = ColorMixerAdjustment.neutral
    changed.red.hue = 11
    let firstIdentity = try #require(ColorMixerRenderIdentity(activeAdjustment: first))
    let changedIdentity = try #require(ColorMixerRenderIdentity(activeAdjustment: changed))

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
