//
//  AppContainer.swift
//  AmbientLight
//
//  Created by Hiroshi Kimura on 2026/02/12.
//

import SwiftUI

@Observable
final class AppContainer {

  let defaults: UserDefaults
  let screenBrightness: ScreenBrightness
  let observerLocation: ObserverLocation
  let weatherReport = WeatherReport()

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    screenBrightness = ScreenBrightness(defaults: defaults)
    observerLocation = ObserverLocation(defaults: defaults)
  }

  private var isAppActive = false
  private var isInForeground = false
  private var isLightEmissionActive = true

  /// Updates whether Dusklit is currently the foreground interactive scene.
  ///
  /// Brightness stays overridden while the app is only inactive, such as
  /// under Control Center, so adjusting it there does not fight the app.
  func setScenePhase(_ scenePhase: ScenePhase) {
    isAppActive = scenePhase == .active
    switch scenePhase {
    case .active:
      isInForeground = true
    case .background:
      isInForeground = false
    default:
      break
    }
    synchronizeDisplay()
  }

  /// Updates whether the display should stay awake for an emitting light session.
  ///
  /// Timer expiration sets this to `false`, allowing the system to sleep again
  /// even while the app remains in the foreground on a black resting screen.
  func setLightEmissionActive(_ isActive: Bool) {
    isLightEmissionActive = isActive
    synchronizeDisplay()
  }

  private func synchronizeDisplay() {
    UIApplication.shared.isIdleTimerDisabled = isAppActive && isLightEmissionActive
    screenBrightness.setEngaged(isInForeground && isLightEmissionActive)
  }

}
