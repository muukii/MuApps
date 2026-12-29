import Photos
import Testing

@testable import Farg

/// Verifies the source-version contract used by the Photos picker.
@Suite("Photos video import")
struct PhotosVideoImportTests {

  @Test
  func requestsOriginalFootageInsteadOfPhotosAdjustments() {
    let options = PhotoKitVideoAssetRequest.makeOptions()

    #expect(options.version == .original)
    #expect(options.deliveryMode == .highQualityFormat)
    #expect(options.isNetworkAccessAllowed)
  }
}
