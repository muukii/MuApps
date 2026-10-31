import Testing

@testable import Viewfinder

struct PhotoStateTests {
  @Test func eachPreferenceResolvesToTheSizeTheShutterUses() {
    let photo = PhotoState(resolutions: [
      PhotoResolution(width: 4032, height: 3024),
      PhotoResolution(width: 8064, height: 6048),
    ])
    #expect(photo.resolution(for: .standard) == PhotoResolution(width: 4032, height: 3024))
    #expect(photo.resolution(for: .full) == PhotoResolution(width: 8064, height: 6048))
  }

  @Test func aLensWithOneSizeResolvesBothPreferencesToIt() {
    let photo = PhotoState(resolutions: [PhotoResolution(width: 4032, height: 3024)])
    #expect(photo.resolution(for: .standard) == photo.resolution(for: .full))
  }

  @Test func noResolutionBeforeConfiguration() {
    #expect(PhotoState().resolution(for: .full) == nil)
  }

  @Test func formatLabels() {
    #expect([PhotoFormat.jpeg, .heif, .appleProRAW].map(\.label) == ["JPEG", "HEIF", "ProRAW"])
  }
}
