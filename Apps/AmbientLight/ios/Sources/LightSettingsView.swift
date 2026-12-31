import SwiftUI

/// The settings that are not part of adjusting the light: the place its sky is
/// seen from, how location is used, its weather, and the privacy policy and support.
///
/// The policy and contact match the app's existing public privacy page. Opening
/// this sheet leaves the running timer unchanged.
struct LightSettingsView: View {

  /// The time the light shows.
  let skyDate: Date
  let coordinate: GeographicCoordinate
  let isLocationDenied: Bool
  let isLocationEstimated: Bool

  @AppStorage(WeatherReport.storageKey) private var isWeatherWanted = false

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
            Text("Dusklit uses your approximate location to follow the sky above you. The calculation happens on this device. The map is loaded from Apple.")
          }
        }

        Section {
          Toggle("Show Weather", isOn: $isWeatherWanted)
            // The white tint of the app would hide the white knob.
            .tint(.green)
          Link("Weather Data Sources", destination: WeatherReport.dataSources)
        } header: {
          Text("Weather")
        } footer: {
          if isLocationEstimated {
            Text("The weather needs your location, which is not known.")
          } else {
            Text("Draws the next 24 hours on the light while the controls are hidden. The weather comes from Apple, which receives your approximate location for it.")
          }
        }

        Section("Privacy & Support") {
          Link("Privacy Policy", destination: LightSupport.privacyPolicy)
          Link("Contact Support", destination: URL(string: "mailto:\(LightSupport.email)")!)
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

#Preview {
  LightSettingsView(
    skyDate: .now,
    coordinate: GeographicCoordinate(latitude: 35.7, longitude: 139.8),
    isLocationDenied: true,
    isLocationEstimated: true
  )
}
