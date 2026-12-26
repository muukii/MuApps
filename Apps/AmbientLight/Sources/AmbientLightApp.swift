//
//  AmbientLightApp.swift
//  AmbientLight
//
//  Created by Hiroshi Kimura on 2026/02/09.
//

import MuAppRuntime
import SwiftUI

@main
struct AmbientLightApp: App {

  private let runtime = AppRuntime(
    migratingDefaults: ["currentPage", "hasSeenLightIntroduction", ScreenBrightness.preferredLevelKey]
  ) { defaults in
    AppContainer(defaults: defaults)
  }
  @Environment(\.scenePhase) private var scenePhase

  var body: some Scene {
    WindowGroup {
      runtime.root { container in
        DeviceHeadroomReader {
          ContentView(defaults: container.defaults)
            .background(.black)
        }
        .environment(container)
        .tint(Color(red: 0.98, green: 0.69, blue: 0.36))
        .statusBarHidden()
        .onChange(of: scenePhase, initial: true) { _, phase in
          container.setScenePhase(phase)
        }
      }
    }
  }

}
