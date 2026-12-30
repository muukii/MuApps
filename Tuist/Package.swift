// swift-tools-version: 6.0
@preconcurrency import PackageDescription

#if TUIST
@preconcurrency import ProjectDescription

/// Build configurations exposed by generated external-package projects.
///
/// Tuist-generated package dependencies must know every custom configuration
/// used by a consuming project. `DebugProduction` retains debug compilation
/// behavior; only Tinycurve supplies its CloudKit-specific bundle settings.
let packageConfigurations: [Configuration] = [
  .debug(name: "Debug"),
  .debug(name: "DebugProduction"),
  .release(name: "Release"),
]

let packageSettings = PackageSettings(
  productTypes: [
    // The app and ToneCurveUI share the same kernel and render-plan caches.
    "BrightroomParametric": .framework,
    "BrightroomGradingKit": .framework,
    "Camera": .framework,
  ],
  baseSettings: .settings(
    base: [
      // Enable Xcode 26's reusable compilation cache for generated Swift
      // package targets.
      "COMPILATION_CACHE_ENABLE_CACHING": "YES",
    ],
    configurations: packageConfigurations
  ),
  targetSettings: [
    // Tuist's external-package conversion does not execute SwiftPM build-tool
    // plugins. Compile the Core Image kernel targets in legacy kernel mode;
    // BrightroomParametric's stitchable and live brush shaders keep their flags.
    "BrightroomGradingKit": .settings(base: [
      "MTL_COMPILER_FLAGS": "$(inherited) -fcikernel -fmetal-math-mode=fast -fmetal-math-fp32-functions=fast",
      "MTLLINKER_FLAGS": "$(inherited) -fcikernel",
      "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) BRIGHTROOM_GRADINGKIT_DEFAULT_LIBRARY",
    ]),
    "BrightroomColorAdjustmentKernels": .settings(base: [
      "MTL_COMPILER_FLAGS": "$(inherited) -fcikernel -fmetal-math-mode=fast -fmetal-math-fp32-functions=fast",
      "MTLLINKER_FLAGS": "$(inherited) -fcikernel",
      "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) BRIGHTROOM_COLOR_ADJUSTMENTS_DEFAULT_LIBRARY",
    ]),
    // TypedIdentifier is linked into JournalVault, which is shared by the app
    // and extension-safe capture modules. Compile the package under the same
    // API availability contract as its extension consumers.
    "TypedIdentifier": .settings(base: [
      "APPLICATION_EXTENSION_API_ONLY": "YES",
    ]),
    // ObjectEdge declares only iOS, so SwiftPM's default macOS floor (10.13)
    // rejects its `@available(iOS 17, *)` Observation code. Verse's native
    // macOS app needs it at its own macOS deployment target.
    "ObjectEdge": .settings(base: [
      "MACOSX_DEPLOYMENT_TARGET": "26.0",
    ]),
  ]
)
#endif

let package = Package(
  name: "MuApps",
  dependencies: [
    .package(path: "../Packages/AudioTimeline"),
    .package(path: "../Packages/TextSelectionGroup"),
    .package(url: "https://github.com/FluidGroup/swift-containerization", exact: "0.6.0"),

    // Image and video feature-graph rendering
    .package(path: "../submodules/Brightroom"),
    .package(url: "https://github.com/FluidGroup/BrightroomGradingKit", revision: "aa512de02c22b3397b88728f72d1540959354e44"),

    // Development inspection
    .package(
      url: "https://github.com/LookInsideApp/LookInside-Release",
      exact: "1.2.0"
    ),
    .package(
      url: "https://github.com/muukii/reveal-sdk-spm",
      exact: "59.0.0"
    ),
    // Development-only catalog that discovers the existing #Preview registry
    // from a regular application executable.
    .package(
      url: "https://github.com/eure/swift-storybook",
      exact: "3.5.0"
    ),

    // YouTube related
    .package(url: "https://github.com/alexeichhorn/YouTubeKit", from: "0.4.12"),
    .package(url: "https://github.com/apple/swift-algorithms", from: "1.2.1"),

    // Färg's video capture shares the hardware coordinator across camera views.
    .package(
      url: "https://github.com/FluidGroup/swiftui-camera",
      from: "0.1.0"
    ),
    // Tinycurve's ambient audio recording session and controls.
    .package(
      url: "https://github.com/FluidGroup/swiftui-microphone",
      revision: "6008aaa09c3912be967cdbdfa60c780183c93596"
    ),

    // UI components
    // The shared design system: colors, type, spacing, corners, and buttons.
    .package(
      url: "https://github.com/muukii/mu-ui",
      revision: "87e730713148ef81f3d42b17759e70da1993b822"
    ),
    .package(url: "https://github.com/FluidGroup/swiftui-object-edge", from: "1.0.0"),
    .package(url: "https://github.com/FluidGroup/swiftui-gaussian-linear-gradient.git", from: "0.2.0"),
    .package(url: "https://github.com/FluidGroup/swiftui-backdrop-blur", from: "1.0.0"),
    // Verse uses the threshold and animation parameters removed in 0.6.
    .package(url: "https://github.com/FluidGroup/swiftui-scroll-edge-effect.git", .upToNextMinor(from: "0.5.0")),
    .package(url: "https://github.com/FluidGroup/swiftui-ring-slider", from: "0.2.0"),
    .package(url: "https://github.com/FluidGroup/swiftui-async-multiplex-image", from: "1.0.0"),
    .package(url: "https://github.com/FluidGroup/swiftui-support.git", from: "0.13.0"),
    .package(path: "../submodules/swiftui-snap-dragging-modifier"),
    .package(
      url: "https://github.com/FluidGroup/NextGrowingTextView.git",
      revision: "95bbe28f3a6cef6fc0de4f2e5e1be77f8626c324"
    ),
    .package(url: "https://github.com/FluidGroup/swiftui-persistent-control.git", revision: "093554c7a02642acb306b8e8482fd3b8322314f3"),
    .package(url: "https://github.com/nikstar/VariableBlur", from: "1.3.0"),
    // Canonical URL of swift-dynamic-list. This revision adds PullingControl
    // while retaining the workspace's SwiftUIIntrospect 26 compatibility.
    .package(url: "https://github.com/FluidGroup/swiftui-list-support", revision: "d04acc376a71407bbf9ef73ed8358027e9546c84"),
    .package(url: "https://github.com/siteline/swiftui-introspect", "1.3.0"..<"27.0.0"),
    .package(url: "https://github.com/dmrschmidt/DSWaveformImage", from: "14.2.2"),
    .package(url: "https://github.com/muukii/swift-macro-hex-color", from: "0.1.1"),
    .package(
      url: "https://github.com/VergeGroup/swift-cloud-kit-stack",
      revision: "12ac3311a82608b30d07b318262950f61d42c80d"
    ),
    // User-initiated background work with Live Activity progress.
    .package(
      url: "https://github.com/FluidGroup/swift-continued-background-task",
      revision: "6dab6580f8a8c13190cefffdc9425347b4f51120"
    ),

    // State management and utilities
    .package(url: "https://github.com/VergeGroup/swift-typed-identifier", from: "2.0.4"),
    .package(path:"../submodules/swift-state-graph"),
    .package(url: "https://github.com/VergeGroup/Wrap", from: "4.0.0"),
    .package(url: "https://github.com/VergeGroup/swift-concurrency-task-manager", from: "2.1.4"),
    .package(url: "https://github.com/dagronf/SwiftSubtitles", from: "0.5.0"),
    .package(url: "https://github.com/Alamofire/Alamofire.git", from: "5.10.2"),

  ]
)
