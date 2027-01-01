import BrightroomParametric
import Testing

@testable import Farg
@testable import FargMedia

@Suite("Color Mixer preview cache")
struct ColorMixerPreviewRegressionTests {

  @Test
  func authoredChangesInvalidateBothPreviewCacheKeys() throws {
    var first = ColorMixerFeature.Bands.neutral
    first.red.hue = 10
    var changed = ColorMixerFeature.Bands.neutral
    changed.red.hue = 11
    let firstIdentity = try #require(ColorMixerFeature.RenderKey(activeBands: first))
    let changedIdentity = try #require(ColorMixerFeature.RenderKey(activeBands: changed))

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
