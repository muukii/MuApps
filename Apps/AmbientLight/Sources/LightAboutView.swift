import SwiftUI

/// Provides access to Calm Light's privacy policy, support contact, and bundled credits.
///
/// The policy and contact match the app's existing public privacy page. Opening
/// this sheet leaves the selected light and its running timer unchanged.
struct LightAboutView: View {

  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        Section("Privacy & Support") {
          Link("Privacy Policy", destination: URL(string: "https://muukii.craft.me/QsAqRHnuZRwvOW")!)
          Link("Contact Support", destination: URL(string: "mailto:muukii.app@gmail.com")!)
        }

        Section("Credits") {
          Text(verbatim: Self.candleColorCredits)
            .font(.footnote)
            .textSelection(.enabled)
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

  // Load the small bundled notice once; keep the attribution shared with the
  // shader's existing resource rather than maintaining another copy in Swift.
  private static let candleColorCredits: String = {
    guard let url = Bundle.main.url(forResource: "CandleColorCredits", withExtension: "txt"),
      let text = try? String(contentsOf: url, encoding: .utf8)
    else {
      assertionFailure("CandleColorCredits.txt must be included in the app bundle.")
      return "Candle color data: CIE 1931 colour-matching functions (2019), adapted under CC BY-SA 4.0. https://doi.org/10.25039/CIE.DS.xvudnb9b"
    }
    return text
  }()
}

#Preview {
  LightAboutView()
}
