import Foundation
import Testing

@testable import AmbientLight

/// What the app leaves for its widget.
struct SharedSkyTests {

  @Test func widgetReadsWhatTheAppWrote() throws {
    let suite = "SharedSkyTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    #expect(SharedSky(from: defaults) == SharedSky(form: .edge, coordinate: nil))

    let known = SharedSky(form: .sides, coordinate: .init(latitude: 35.7, longitude: 139.8))
    known.write(to: defaults)
    #expect(SharedSky(from: defaults) == known)

    // Turning location off must also take the place away from the widget.
    let unknown = SharedSky(form: .sides, coordinate: nil)
    unknown.write(to: defaults)
    #expect(SharedSky(from: defaults) == unknown)
  }
}
