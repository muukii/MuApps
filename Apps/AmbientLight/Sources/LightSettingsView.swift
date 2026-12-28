import MapKit
import SwiftUI

/// The settings that are not part of adjusting the light: the place its sky is
/// seen from, how location is used, and the privacy policy and support.
///
/// The policy and contact match the app's existing public privacy page. Opening
/// this sheet leaves the running timer unchanged.
struct LightSettingsView: View {

  /// The time the light shows.
  let skyDate: Date
  let coordinate: GeographicCoordinate
  let isLocationDenied: Bool
  let isLocationEstimated: Bool

  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL

  var body: some View {
    let sky = SkyEphemeris(date: skyDate, coordinate: coordinate)

    NavigationStack {
      List {
        Section {
          PlaceMap(coordinate: coordinate, isEstimated: isLocationEstimated)
            .frame(height: 180)
            .listRowInsets(EdgeInsets())

          VStack(alignment: .leading, spacing: 4) {
            Text(SkyMoment(sky: sky).summary(sky: sky))
            Text(
              isLocationEstimated
                ? "Place estimated from your time zone" : "Your approximate location"
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
          }

          if isLocationDenied {
            Button("Allow Location in Settings") {
              if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
              }
            }
          }
        } header: {
          Text("Location")
        } footer: {
          if isLocationDenied {
            Text("Location is off, so the sky is estimated from your time zone. Sunrise, sunset and the moon may be off.")
          } else {
            Text("Calm Light uses your approximate location to follow the sky above you. The calculation happens on this device. The map is loaded from Apple.")
          }
        }

        Section("Privacy & Support") {
          Link("Privacy Policy", destination: URL(string: "https://muukii.craft.me/QsAqRHnuZRwvOW")!)
          Link("Contact Support", destination: URL(string: "mailto:muukii.app@gmail.com")!)
        }
      }
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") {
            dismiss()
          }
        }
      }
    }
  }
}

/// The place in use, drawn no more precisely than it is known.
private struct PlaceMap: View {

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

#Preview {
  LightSettingsView(
    skyDate: .now,
    coordinate: GeographicCoordinate(latitude: 35.7, longitude: 139.8),
    isLocationDenied: true,
    isLocationEstimated: true
  )
}
