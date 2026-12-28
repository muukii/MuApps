import CoreLocation
import Observation

/// The place whose sky Calm Light shows.
///
/// The sky needs only a rough position, so this asks for reduced accuracy and
/// keeps a tenth of a degree. The last known place is stored on the device to
/// show the right sky immediately at the next launch. Until a place is known,
/// or when location is not allowed, the time zone stands in for it.
@Observable
final class ObserverLocation: NSObject {

  private(set) var coordinate: GeographicCoordinate
  /// Whether `coordinate` stands in for a place that is not known.
  private(set) var isEstimated: Bool
  private(set) var authorizationStatus: CLAuthorizationStatus

  @ObservationIgnored
  private let manager: CLLocationManager
  @ObservationIgnored
  private let defaults: UserDefaults

  private static let latitudeKey = "observerLatitude"
  private static let longitudeKey = "observerLongitude"

  init(defaults: UserDefaults) {
    self.defaults = defaults
    let manager = CLLocationManager()
    self.manager = manager
    authorizationStatus = manager.authorizationStatus
    #if DEBUG
    let debugCoordinate = SkyClock.debugCoordinate
    #else
    let debugCoordinate: GeographicCoordinate? = nil
    #endif
    let knownCoordinate = debugCoordinate ?? Self.storedCoordinate(in: defaults)
    coordinate = knownCoordinate ?? Self.estimatedCoordinate(for: .current)
    isEstimated = knownCoordinate == nil
    super.init()
    manager.desiredAccuracy = kCLLocationAccuracyReduced
    manager.delegate = self
  }

  /// Whether the person turned location off, so only an estimate is available.
  var isDenied: Bool {
    switch authorizationStatus {
    case .denied, .restricted:
      true
    case .notDetermined, .authorizedAlways, .authorizedWhenInUse:
      false
    @unknown default:
      false
    }
  }

  /// Asks for permission the first time, and refreshes the place afterwards.
  func update() {
    #if DEBUG
    guard SkyClock.debugCoordinate == nil else { return }
    #endif
    switch manager.authorizationStatus {
    case .notDetermined:
      manager.requestWhenInUseAuthorization()
    case .authorizedAlways, .authorizedWhenInUse:
      manager.requestLocation()
    case .denied, .restricted:
      break
    @unknown default:
      break
    }
  }

  /// A place with roughly the right clock: solar noon near midday, at a
  /// middle northern latitude because a time zone does not reveal one.
  nonisolated static func estimatedCoordinate(
    for timeZone: TimeZone,
    at date: Date = .now
  ) -> GeographicCoordinate {
    let standardOffset = Double(timeZone.secondsFromGMT(for: date))
      - timeZone.daylightSavingTimeOffset(for: date)
    return GeographicCoordinate(latitude: 35, longitude: standardOffset / 240)
  }

  private static func storedCoordinate(in defaults: UserDefaults) -> GeographicCoordinate? {
    guard let latitude = defaults.object(forKey: latitudeKey) as? Double,
      let longitude = defaults.object(forKey: longitudeKey) as? Double
    else { return nil }
    return GeographicCoordinate(latitude: latitude, longitude: longitude)
  }

  private func authorizationDidChange() {
    authorizationStatus = manager.authorizationStatus
    if isDenied {
      // Location was turned off, so forget the place it gave.
      defaults.removeObject(forKey: Self.latitudeKey)
      defaults.removeObject(forKey: Self.longitudeKey)
      #if DEBUG
      guard SkyClock.debugCoordinate == nil else { return }
      #endif
      coordinate = Self.estimatedCoordinate(for: .current)
      isEstimated = true
    } else if authorizationStatus != .notDetermined {
      update()
    }
  }

  private func receive(latitude: Double, longitude: Double) {
    let rounded = GeographicCoordinate(
      latitude: (latitude * 10).rounded() / 10,
      longitude: (longitude * 10).rounded() / 10
    )
    defaults.set(rounded.latitude, forKey: Self.latitudeKey)
    defaults.set(rounded.longitude, forKey: Self.longitudeKey)
    coordinate = rounded
    isEstimated = false
  }
}

// Core Location calls back on the thread that created the manager: the main thread.
extension ObserverLocation: CLLocationManagerDelegate {

  nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    MainActor.assumeIsolated { authorizationDidChange() }
  }

  nonisolated func locationManager(
    _ manager: CLLocationManager,
    didUpdateLocations locations: [CLLocation]
  ) {
    guard let coordinate = locations.last?.coordinate else { return }
    MainActor.assumeIsolated {
      receive(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
    // Keep the last known or estimated place; the next activation tries again.
  }
}
