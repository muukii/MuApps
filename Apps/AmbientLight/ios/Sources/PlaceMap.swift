import MapKit
import SwiftUI

/// The place in use, drawn no more precisely than it is known.
struct PlaceMap: View {

  /// Covers the rounding to a tenth of a degree and the reduced accuracy.
  private static let uncertainty: CLLocationDistance = 8_000

  let coordinate: GeographicCoordinate
  let isEstimated: Bool

  var body: some View {
    let center = CLLocationCoordinate2D(
      latitude: coordinate.latitude,
      longitude: coordinate.longitude
    )
    // An estimate only tells the part of the world, so it gets no mark.
    let span = isEstimated ? 40 : 0.25

    Map(
      position: .constant(
        .region(
          MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)
          )
        )
      ),
      interactionModes: []
    ) {
      if !isEstimated {
        MapCircle(center: center, radius: Self.uncertainty)
          .foregroundStyle(.white.opacity(0.25))
          .stroke(.white, lineWidth: 1.5)
      }
    }
    .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
    .accessibilityLabel("Map")
  }
}
