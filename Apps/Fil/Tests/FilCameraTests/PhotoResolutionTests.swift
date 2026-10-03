import CoreMedia
import Testing

@testable import FilCamera

@Suite("Photo resolution options")
struct PhotoResolutionTests {

  private let twelveMegapixels = CMVideoDimensions(width: 4032, height: 3024)
  private let twentyFourMegapixels = CMVideoDimensions(width: 5712, height: 4284)
  private let fortyEightMegapixels = CMVideoDimensions(width: 8064, height: 6048)

  @Test
  func highResolutionSensorOffersStandardAndFullSizes() {
    let resolutions = PhotoResolution.captureResolutions(
      fromSupportedMaxPhotoDimensions: [
        twelveMegapixels, twentyFourMegapixels, fortyEightMegapixels,
      ]
    )

    #expect(resolutions.map(\.megapixels) == [12, 48])
  }

  @Test
  func deferredDeliveryOnlySizeIsNeverOffered() {
    let resolutions = PhotoResolution.captureResolutions(
      fromSupportedMaxPhotoDimensions: [twelveMegapixels, twentyFourMegapixels]
    )

    #expect(resolutions == [PhotoResolution(width: 4032, height: 3024)])
  }

  @Test
  func standardSensorOffersOneSize() {
    let resolutions = PhotoResolution.captureResolutions(
      fromSupportedMaxPhotoDimensions: [twelveMegapixels]
    )

    #expect(resolutions.map(\.megapixels) == [12])
  }

  @Test
  func unorderedDuplicatesResolveToAscendingUniqueSizes() {
    let resolutions = PhotoResolution.captureResolutions(
      fromSupportedMaxPhotoDimensions: [
        fortyEightMegapixels, twelveMegapixels, fortyEightMegapixels,
      ]
    )

    #expect(
      resolutions == [
        PhotoResolution(width: 4032, height: 3024),
        PhotoResolution(width: 8064, height: 6048),
      ]
    )
  }

  @Test
  func onlyTheLargestSizeRemainsWhenNoStandardSizeExists() {
    let resolutions = PhotoResolution.captureResolutions(
      fromSupportedMaxPhotoDimensions: [fortyEightMegapixels]
    )

    #expect(resolutions.map(\.megapixels) == [48])
  }

  @Test
  func noSupportedSizesOffersNothing() {
    #expect(PhotoResolution.captureResolutions(fromSupportedMaxPhotoDimensions: []).isEmpty)
  }

  @Test
  func preferenceFallsBackToTheOnlySizeOfAStandardCamera() {
    let standardOnly = [PhotoResolution(width: 4032, height: 3024)]
    let standardAndFull = [
      PhotoResolution(width: 4032, height: 3024),
      PhotoResolution(width: 8064, height: 6048),
    ]

    #expect(ResolutionPreference.full.resolution(in: standardAndFull)?.megapixels == 48)
    #expect(ResolutionPreference.standard.resolution(in: standardAndFull)?.megapixels == 12)
    #expect(ResolutionPreference.full.resolution(in: standardOnly)?.megapixels == 12)
    #expect(ResolutionPreference.full.resolution(in: []) == nil)
  }
}
