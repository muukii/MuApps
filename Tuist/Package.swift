// swift-tools-version: 6.0
@preconcurrency import PackageDescription

#if TUIST
@preconcurrency import ProjectDescription

let avifDependencyHeaderSearchPaths: ProjectDescription.SettingValue = .array([
  "$(inherited)",
  "$(SRCROOT)/Sources/avifc",
  "$(SRCROOT)/Sources/avifc/include",
  "$(SRCROOT)/Sources/libavif/include",
  "$(SRCROOT)/../libaom.swift/Sources/libaom/libaom.xcframework/ios-arm64/Headers",
  "$(SRCROOT)/../libaom.swift/Sources/libaom/libaom.xcframework/ios-arm64_x86_64-simulator/Headers",
  "$(SRCROOT)/../libdav1d.swift/Sources/libdav1d.xcframework/ios-arm64/Headers",
  "$(SRCROOT)/../libdav1d.swift/Sources/libdav1d.xcframework/ios-arm64_x86_64-simulator/Headers",
  "$(SRCROOT)/../libsvtav1enc.swift/Sources/libSvtAv1Enc.xcframework/ios-arm64/Headers",
  "$(SRCROOT)/../libsvtav1enc.swift/Sources/libSvtAv1Enc.xcframework/ios-arm64_x86_64-simulator/Headers",
  "$(SRCROOT)/../libwebp-ios/Sources/libsharpyuv.xcframework/ios-arm64/Headers",
  "$(SRCROOT)/../libwebp-ios/Sources/libsharpyuv.xcframework/ios-arm64_x86_64-simulator/Headers",
  "$(SRCROOT)/../libwebp-ios/Sources/libwebp.xcframework/ios-arm64/Headers",
  "$(SRCROOT)/../libwebp-ios/Sources/libwebp.xcframework/ios-arm64_x86_64-simulator/Headers",
  "$(SRCROOT)/../libyuv.swift/Sources/libyuv.xcframework/ios-arm64/Headers",
  "$(SRCROOT)/../libyuv.swift/Sources/libyuv.xcframework/ios-arm64_x86_64-simulator/Headers",
])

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
  // Package products use Tuist's default static linkage. Tinycurve's app-local
  // modules are static too, so each executable host owns one package copy.
  productTypes: [:],
  baseSettings: .settings(
    base: [
      // Enable Xcode 26's reusable compilation cache for generated Swift
      // package targets.
      "COMPILATION_CACHE_ENABLE_CACHING": "YES",
    ],
    configurations: packageConfigurations
  ),
  targetSettings: [
    // TypedIdentifier is linked into JournalVault, which is shared by the app
    // and extension-safe capture modules. Compile the package under the same
    // API availability contract as its extension consumers.
    "TypedIdentifier": .settings(base: [
      "APPLICATION_EXTENSION_API_ONLY": "YES",
    ]),
    "avifc": .settings(base: [
      "HEADER_SEARCH_PATHS": avifDependencyHeaderSearchPaths,
    ]),
    "libavif": .settings(base: [
      "HEADER_SEARCH_PATHS": avifDependencyHeaderSearchPaths,
    ]),
  ]
)
#endif

let package = Package(
  name: "MuApps",
  dependencies: [
    // Image and video feature-graph rendering
    .package(path: "../submodules/Brightroom"),

    // Development inspection
    .package(
      url: "https://github.com/muukii/reveal-sdk-spm",
      exact: "59.0.0"
    ),
    // Development-only catalog that discovers the existing #Preview registry
    // from a regular application executable.
    .package(
      url: "https://github.com/eure/swift-storybook",
      exact: "3.1.2"
    ),

    // YouTube related
    .package(url: "https://github.com/alexeichhorn/YouTubeKit", from: "0.4.8"),
    .package(url: "https://github.com/apple/swift-algorithms", from: "1.2.1"),

    // UI components
    .package(url: "https://github.com/FluidGroup/swiftui-object-edge", from: "1.0.0"),
    .package(url: "https://github.com/FluidGroup/swiftui-gaussian-linear-gradient.git", from: "0.2.0"),
    .package(url: "https://github.com/FluidGroup/swiftui-scroll-edge-effect.git", from: "0.1.2"),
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
    // Bumped to the iOS 26 support revision (#64): the prior revision capped
    // SwiftUIIntrospect at `from: 1.3.0` (< 2.0.0), and 1.3.0 has no `.v26`, so an
    // introspect closure never fires on iOS 26+. This revision relaxes it to
    // `from: 26.0.0`, letting introspect resolve to 26.x workspace-wide.
    .package(url: "https://github.com/FluidGroup/swift-dynamic-list", revision: "ca86e8c834b31e27710cb5acd4433c29b4ba6d93"),
    .package(url: "https://github.com/siteline/swiftui-introspect", "1.3.0"..<"27.0.0"),
    .package(url: "https://github.com/dmrschmidt/DSWaveformImage", from: "14.2.2"),
    .package(url: "https://github.com/muukii/swift-macro-hex-color", from: "0.1.1"),
    .package(path: "../Apps/Journal/Packages/CloudKitSupport"),

    // State management and utilities
    .package(url: "https://github.com/VergeGroup/swift-typed-identifier", from: "2.0.4"),
    .package(path:"../submodules/swift-state-graph"),
    .package(url: "https://github.com/VergeGroup/Wrap", from: "4.0.0"),
    .package(url: "https://github.com/VergeGroup/swift-concurrency-task-manager", from: "2.1.4"),
    .package(url: "https://github.com/dagronf/SwiftSubtitles", from: "0.5.0"),
    .package(url: "https://github.com/Alamofire/Alamofire.git", from: "5.10.2"),

    // Media conversion
    .package(url: "https://github.com/awxkee/avif.swift", from: "1.0.0"),
  ]
)
