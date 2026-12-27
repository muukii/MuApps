//
//  AmbientLightApp.swift
//  AmbientLight
//
//  Created by Hiroshi Kimura on 2026/02/09.
//

import Containerization
import MuAppRuntime
import SwiftUI

@main
struct AmbientLightApp: App {

  private let runtime = AppRuntime<AmbientLightServices>()
  @Environment(\.scenePhase) private var scenePhase

  var body: some Scene {
    WindowGroup {
      runtime.root { services in
        let container = services.container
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

@MainActor
private final class AmbientLightServices: AppInstance {
  let context: AppContext
  let container: AppContainer

  init(context: AppContext) {
    self.context = context
    container = AppContainer(defaults: context.defaults)
  }

  func shutdown() async {
    container.setScenePhase(.background)
    container.screenBrightness.shutdown()
  }
}
