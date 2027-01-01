//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//
// Färg — a parametric (FeatureTree) LUT-on-video editor and exporter.
// Built on BrightroomParametric. Designed to grow into a standalone product.
//

import AVFoundation
import Containerization
import FargMedia
import MuAppRuntime
import SwiftUI

/// UserDefaults keys that control Färg's app-level presentation.
private enum FargDefaults {

  /// Whether the first-launch introduction has finished on this device.
  static let hasCompletedOnboarding = "farg.onboarding.completed"
}

/// Configures process-wide policies before presenting Färg's first scene.
@main
struct FargApp: App {

  init() {
    // AVFoundation requires this opt-in before the first player or player item
    // is initialized; changing the policy after that point raises an exception.
    AVPlayer.isObservationEnabled = true

    VideoPlaybackAudioSessionPolicy.configureForMixedPlayback()
  }

  var body: some Scene {
    WindowGroup {
      FargServices.runtime.root { services in
        FargAppRootView(services: services)
          .task {
            FargGestureHaptics.prepareSharedEngine()
          }
      }
    }
  }
}

@MainActor
final class FargServices: AppInstance {
  // Shortcuts can launch the app before the first scene appears.
  static let runtime = AppRuntime<FargServices>()

  let context: AppContext
  let library: LUTLibrary
  let defaultVideoFolder: DefaultVideoFolderStore
  let previewSamples: LUTPreviewSampleLibrary
  let shortcutImports = ShortcutVideoImportCenter()
  let exports: BackgroundExportCoordinator
  let cacheDirectory: URL

  init(context: AppContext) {
    self.context = context
    cacheDirectory = URL.cachesDirectory.appending(path: context.resourceName)
    exports = BackgroundExportCoordinator(directory: cacheDirectory.appending(path: "Exports"))
    library = LUTLibrary(applicationSupport: context.directory)
    defaultVideoFolder = DefaultVideoFolderStore(
      indexURL: context.directory.appending(path: "default-video-folder.json")
    )
    previewSamples = LUTPreviewSampleLibrary(applicationSupport: context.directory)
  }

  func shutdown() async {
    await exports.shutdown()
    await library.shutdown()
  }
}

/// Routes a first launch through onboarding before constructing the editor home.
private struct FargAppRootView: View {

  let services: FargServices

  @AppStorage(FargDefaults.hasCompletedOnboarding)
  private var hasCompletedOnboarding = false

  var body: some View {
    Group {
      if hasCompletedOnboarding {
        RootView(
          library: services.library,
          defaultVideoFolder: services.defaultVideoFolder,
          previewSamples: services.previewSamples,
          shortcutImports: services.shortcutImports,
          exports: services.exports
        )
        .transition(.opacity)
      } else {
        FargOnboardingView(
          onComplete: {
            hasCompletedOnboarding = true
          }
        )
        .transition(.opacity)
      }
    }
    .animation(.smooth, value: hasCompletedOnboarding)
  }
}

#Preview {
  RoundedRectangle(cornerRadius: 1)
    .foregroundStyle(.secondary)

    .overlay {
      ConcentricRectangle()
        .foregroundStyle(.quaternary)
        .padding()
    }
    .foregroundStyle(.background)
}
