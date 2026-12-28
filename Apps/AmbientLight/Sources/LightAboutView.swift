import SwiftUI

/// Explains how Calm Light uses location, and links to its privacy policy and support.
///
/// The policy and contact match the app's existing public privacy page. Opening
/// this sheet leaves the running timer unchanged.
struct LightAboutView: View {

  let isLocationDenied: Bool

  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL

  var body: some View {
    NavigationStack {
      List {
        Section {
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
            Text("Calm Light uses your approximate location to follow the sky above you. The calculation happens on this device. The small map is loaded from Apple.")
          }
        }

        Section("Privacy & Support") {
          Link("Privacy Policy", destination: URL(string: "https://muukii.craft.me/QsAqRHnuZRwvOW")!)
          Link("Contact Support", destination: URL(string: "mailto:muukii.app@gmail.com")!)
        }
      }
      .navigationTitle("About Calm Light")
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
  LightAboutView(isLocationDenied: true)
}
