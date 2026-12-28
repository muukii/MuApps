import SwiftUI

/// Calm Light's own screen brightness, kept only while the light is showing.
///
/// Calm Light leaves the device brightness alone until the person adjusts it
/// in the app. From then on, it applies the remembered level whenever the
/// light comes to the foreground, and returns the brightness the device had
/// before whenever the app moves to the background or the timer turns the
/// light off. Changes made elsewhere while the light is showing, such as in
/// Control Center, become the new remembered level.
@Observable
final class ScreenBrightness {

  /// The screen's current brightness, from 0 to 1.
  private(set) var level: Double = 0.5

  @ObservationIgnored
  private var preferredLevel: Double? {
    get { defaults.object(forKey: Self.preferredLevelKey) as? Double }
    set { defaults.set(newValue, forKey: Self.preferredLevelKey) }
  }

  /// The device's brightness before Calm Light changed it, while overriding.
  @ObservationIgnored
  private var deviceLevel: Double?

  /// The value Calm Light last applied. It stays when someone else changes the
  /// brightness, so a late notification about an older value corrects itself.
  @ObservationIgnored
  private var appliedLevel: Double?

  @ObservationIgnored
  private var isEngaged = false

  @ObservationIgnored
  private var observation: (any NSObjectProtocol)?

  static let preferredLevelKey = "screenBrightness"
  private let defaults: UserDefaults

  init(defaults: UserDefaults) {
    self.defaults = defaults
    observation = NotificationCenter.default.addObserver(
      forName: UIScreen.brightnessDidChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.screenBrightnessDidChange()
      }
    }
  }

  func shutdown() {
    if let observation {
      NotificationCenter.default.removeObserver(observation)
      self.observation = nil
    }
  }

  /// Applies the remembered level while the light is showing, and returns
  /// the device's own level otherwise.
  func setEngaged(_ engaged: Bool) {
    guard engaged != isEngaged else { return }
    isEngaged = engaged

    if engaged {
      if let preferredLevel {
        apply(preferredLevel)
      } else {
        refreshLevel()
      }
    } else {
      appliedLevel = nil
      if let deviceLevel {
        self.deviceLevel = nil
        screen?.brightness = deviceLevel
      }
      refreshLevel()
    }
  }

  /// Sets and remembers Calm Light's brightness.
  func setLevel(_ value: Double) {
    let value = min(max(value, 0), 1)
    preferredLevel = value
    guard isEngaged else { return }
    apply(value)
  }

  private func apply(_ value: Double) {
    guard let screen else { return }
    if deviceLevel == nil {
      deviceLevel = screen.brightness
    }
    appliedLevel = value
    screen.brightness = value
    level = value
  }

  private func screenBrightnessDidChange() {
    refreshLevel()
    if isEngaged, appliedLevel != nil {
      // Someone else may have changed the brightness while the light was showing.
      preferredLevel = level
    }
  }

  private func refreshLevel() {
    if let screen {
      level = Self.level(reading: screen.brightness, applied: appliedLevel)
    }
  }

  /// The level to show when the screen reports `reading`.
  ///
  /// iOS rounds the brightness it reports to steps of 0.05. A reading that is
  /// only the rounded form of the applied level means nothing has changed, and
  /// showing it would pull the slider away from where the person left it.
  nonisolated static func level(reading: Double, applied: Double?) -> Double {
    guard let applied, abs(reading - applied) < 0.03 else {
      return reading
    }
    return applied
  }

  /// Calm Light presents a single window scene.
  private var screen: UIScreen? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    return (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.screen
  }
}
