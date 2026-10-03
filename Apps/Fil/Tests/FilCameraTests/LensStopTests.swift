import CoreGraphics
import Testing

@testable import FilCamera

@Suite("Lens stop derivation")
struct LensStopTests {

  @Test
  func tripleCameraWithHighResolutionMainOffersTheCropStop() {
    let stops = LensStop.stops(
      cameras: [(.ultraWide, 1), (.wide, 2), (.telephoto, 6)],
      displayZoomFactorMultiplier: 0.5,
      offersMainCameraCrop: true
    )

    #expect(
      stops == [
        LensStop(camera: .ultraWide, cameraZoomFactor: 1, displayZoomFactor: 0.5),
        LensStop(camera: .wide, cameraZoomFactor: 1, displayZoomFactor: 1),
        LensStop(camera: .wide, cameraZoomFactor: 2, displayZoomFactor: 2),
        LensStop(camera: .telephoto, cameraZoomFactor: 1, displayZoomFactor: 3),
      ]
    )
  }

  @Test
  func fiveTimesTelephotoKeepsTheCropStopBelowIt() {
    let stops = LensStop.stops(
      cameras: [(.ultraWide, 1), (.wide, 2), (.telephoto, 10)],
      displayZoomFactorMultiplier: 0.5,
      offersMainCameraCrop: true
    )

    #expect(stops.map(\.displayZoomFactor) == [0.5, 1, 2, 5])
  }

  @Test
  func dualWideCameraWithoutHighResolutionMainOffersPhysicalCamerasOnly() {
    let stops = LensStop.stops(
      cameras: [(.ultraWide, 1), (.wide, 2)],
      displayZoomFactorMultiplier: 0.5,
      offersMainCameraCrop: false
    )

    #expect(stops.map(\.camera) == [.ultraWide, .wide])
    #expect(stops.map(\.displayZoomFactor) == [0.5, 1])
  }

  @Test
  func telephotoAtTwoTimesReplacesTheCropStop() {
    // A wide + 2× telephoto dual camera already reaches 2× optically.
    let stops = LensStop.stops(
      cameras: [(.wide, 1), (.telephoto, 2)],
      displayZoomFactorMultiplier: 1,
      offersMainCameraCrop: true
    )

    #expect(
      stops == [
        LensStop(camera: .wide, cameraZoomFactor: 1, displayZoomFactor: 1),
        LensStop(camera: .telephoto, cameraZoomFactor: 1, displayZoomFactor: 2),
      ]
    )
  }

  @Test
  func singleHighResolutionCameraOffersItsCrop() {
    let stops = LensStop.stops(
      cameras: [(.wide, 1)],
      displayZoomFactorMultiplier: 1,
      offersMainCameraCrop: true
    )

    #expect(
      stops == [
        LensStop(camera: .wide, cameraZoomFactor: 1, displayZoomFactor: 1),
        LensStop(camera: .wide, cameraZoomFactor: 2, displayZoomFactor: 2),
      ]
    )
  }

  @Test
  func singleStandardCameraOffersOneStop() {
    let stops = LensStop.stops(
      cameras: [(.wide, 1)],
      displayZoomFactorMultiplier: 1,
      offersMainCameraCrop: false
    )

    #expect(stops == [LensStop(camera: .wide, cameraZoomFactor: 1, displayZoomFactor: 1)])
  }

  @Test
  func onlyTheCropStopIsACrop() {
    let stops = LensStop.stops(
      cameras: [(.ultraWide, 1), (.wide, 2), (.telephoto, 8)],
      displayZoomFactorMultiplier: 0.5,
      offersMainCameraCrop: true
    )

    #expect(stops.map(\.isCrop) == [false, false, true, false])
  }
}
