import SwiftUI

/// Dusklit on Apple TV: the same light, around which everything is reached with
/// the remote.
///
/// The few values to remember go straight to the standard defaults. An Apple TV
/// promises to keep nothing else that an app writes, so there is no container of
/// `MuAppRuntime` here.
@main
struct AmbientLightTVApp: App {

  @State private var observerLocation = ObserverLocation(defaults: .standard)

  var body: some Scene {
    WindowGroup {
      DeviceHeadroomReader {
        TVContentView(observerLocation: observerLocation)
          .background(.black)
      }
      .tint(.white)
      .preferredColorScheme(.dark)
    }
  }
}
