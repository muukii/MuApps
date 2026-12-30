import Foundation

/// What the widget needs from the app to show the same light.
///
/// The app keeps its own settings in its container, which the widget cannot
/// open. It leaves a copy of these few in the App Group instead.
nonisolated struct SharedSky: Equatable, Sendable {

  var form: SkyLightForm
  /// The known place, or `nil` while the time zone stands in for it.
  var coordinate: GeographicCoordinate?

  static let widgetKind = "SkyLight"
  static let appGroup = "group.app.muukii.ambientlight"

  private static let latitudeKey = "observerLatitude"
  private static let longitudeKey = "observerLongitude"

  init(form: SkyLightForm, coordinate: GeographicCoordinate?) {
    self.form = form
    self.coordinate = coordinate
  }

  init(from defaults: UserDefaults) {
    form = defaults.string(forKey: SkyLightForm.storageKey).flatMap(SkyLightForm.init) ?? .edge
    if let latitude = defaults.object(forKey: Self.latitudeKey) as? Double,
      let longitude = defaults.object(forKey: Self.longitudeKey) as? Double
    {
      coordinate = GeographicCoordinate(latitude: latitude, longitude: longitude)
    }
  }

  func write(to defaults: UserDefaults) {
    defaults.set(form.rawValue, forKey: SkyLightForm.storageKey)
    // Setting nil removes the value, so a place that was turned off is forgotten.
    defaults.set(coordinate?.latitude, forKey: Self.latitudeKey)
    defaults.set(coordinate?.longitude, forKey: Self.longitudeKey)
  }
}
