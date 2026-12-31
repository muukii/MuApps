import CoreImage.CIFilterBuiltins
import SwiftUI

/// An Apple TV opens neither web pages nor mail, so the privacy policy is a code for a
/// phone to scan and the support address is text.
struct TVSettingsView: View {

  /// The time the light shows.
  let skyDate: Date
  let coordinate: GeographicCoordinate
  let isLocationDenied: Bool
  let isLocationEstimated: Bool

  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL

  var body: some View {
    let sky = SkyEphemeris(date: skyDate, coordinate: coordinate)

    HStack(alignment: .top, spacing: 96) {
      VStack(alignment: .leading, spacing: 32) {
        PlaceMap(coordinate: coordinate, isEstimated: isLocationEstimated)
          .frame(height: 440)
          .clipShape(.rect(cornerRadius: 32))
          // Even a map that does not move takes the focus, ahead of the button.
          .disabled(true)

        VStack(alignment: .leading, spacing: 8) {
          Text(SkyMoment(sky: sky).summary(sky: sky))
            .font(.headline)
          Text(
            isLocationEstimated
              ? "Place estimated from your time zone" : "Your approximate location"
          )
          .foregroundStyle(.secondary)
        }

        Text(
          isLocationDenied
            ? "Location is off, so the sky is estimated from your time zone. Sunrise, sunset and the moon may be off."
            : "Dusklit uses your approximate location to follow the sky above you. The calculation happens on this device. The map is loaded from Apple."
        )
        .font(.callout)
        .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      VStack(alignment: .leading, spacing: 48) {
        VStack(alignment: .leading, spacing: 16) {
          Text("Privacy Policy")
            .font(.headline)
          QRCode(text: LightSupport.privacyPolicy.absoluteString)
            .frame(width: 280, height: 280)
          Text("Scan with your phone to read it.")
            .font(.callout)
            .foregroundStyle(.secondary)
        }

        VStack(alignment: .leading, spacing: 8) {
          Text("Contact Support")
            .font(.headline)
          Text(LightSupport.email)
            .foregroundStyle(.secondary)
        }

        HStack(spacing: 24) {
          Button("Done") { dismiss() }
          if isLocationDenied {
            Button("Allow Location in Settings") {
              if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
              }
            }
          }
        }
      }
      .fixedSize(horizontal: true, vertical: false)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    // A cover has no background of its own, so the controls would show through the words.
    .background(.thickMaterial, ignoresSafeAreaEdges: .all)
  }
}

/// A code for the camera of a phone.
private struct QRCode: View {

  let text: String

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 24)
        .fill(.white)
      if let image {
        Image(decorative: image, scale: 1)
          .interpolation(.none)
          .resizable()
          .padding(24)
      }
    }
    .accessibilityHidden(true)
  }

  private var image: CGImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(text.utf8)
    guard let output = filter.outputImage else { return nil }
    return CIContext().createCGImage(output, from: output.extent)
  }
}

#Preview {
  TVSettingsView(
    skyDate: .now,
    coordinate: GeographicCoordinate(latitude: 35.7, longitude: 139.8),
    isLocationDenied: true,
    isLocationEstimated: true
  )
}
