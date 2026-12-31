import ProjectDescription
import ProjectDescriptionHelpers

let ambientLightInfoPlist: InfoPlist = .extendingDefault(with: [
  "CFBundleDisplayName": "Dusklit",
  "CFBundleShortVersionString": "$(MARKETING_VERSION)",
  "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
  "ITSAppUsesNonExemptEncryption": false,
  "LSApplicationCategoryType": "public.app-category.lifestyle",
  "LSApplicationQueriesSchemes": .array(["instagram-stories"]),
  "NSLocationDefaultAccuracyReduced": true,
  "NSLocationWhenInUseUsageDescription":
    "Dusklit follows the light of the sky above you, and shows the area on a small map.",
  "NSPhotoLibraryAddUsageDescription":
    "Dusklit adds the posters you choose to save to your photos.",
  "UIApplicationSupportsIndirectInputEvents": true,
  "UILaunchScreen": .dictionary([:]),
  // Tuist writes armv7, which no Apple TV has. Device builds for iPhone always said arm64.
  "UIRequiredDeviceCapabilities": .array(["arm64"]),
  "UIStatusBarHidden": true,
  "UISupportedInterfaceOrientations": .array([
    "UIInterfaceOrientationPortrait",
    "UIInterfaceOrientationLandscapeLeft",
    "UIInterfaceOrientationLandscapeRight",
  ]),
  "UISupportedInterfaceOrientations~ipad": .array([
    "UIInterfaceOrientationPortrait",
    "UIInterfaceOrientationPortraitUpsideDown",
    "UIInterfaceOrientationLandscapeLeft",
    "UIInterfaceOrientationLandscapeRight",
  ]),
  "UIUserInterfaceStyle": "Dark",
])

/// One target and not two, so that they share a bundle identifier and are one app on the
/// App Store.
let ambientLightDestinations: Destinations = [.iPhone, .iPad, .appleTv]
let ambientLightDeploymentTargets: DeploymentTargets = .multiplatform(
  iOS: DeploymentTargets.app.iOS,
  tvOS: "26.1"
)

/// The light in `Sources/Sky` is shared. Only the screens around it differ, since one
/// is touched and the other is used with a remote. Xcode filters single files, not
/// folders, so a new file for one of the two belongs in its list.
let phoneOnlySources = [
  "AmbientLight.icon",
  "AmbientLightApp.swift",
  "AppContainer.swift",
  "BrightnessSlider.swift",
  "ContentView.swift",
  "HDRColorTestView.swift",
  "HDRProbe.swift",
  "LightControls.swift",
  "LightIntroductionView.swift",
  "LightSettingsView.swift",
  "Poster/InstagramStory.swift",
  "Poster/Poster.swift",
  "Poster/PosterCanvas.swift",
  "Poster/PosterFormat.swift",
  "Poster/PosterMoment.swift",
  "Poster/PosterStyle.swift",
  "Poster/PosterTypeface.swift",
  "Poster/PosterView.swift",
  "ScreenBrightness.swift",
  "TimeRuler.swift",
  "Weather/WeatherCurve.swift",
  "Weather/WeatherForecast.swift",
  "Weather/WeatherKitForecast.swift",
  "Weather/WeatherLine.swift",
  "Weather/WeatherOverlay.swift",
  "Weather/WeatherReport.swift",
]
let televisionOnlySources = [
  "TV/AmbientLightTVApp.swift",
  "TV/TVContentView.swift",
  "TV/TVControls.swift",
  "TV/TVIntroductionView.swift",
  "TV/TVSettingsView.swift",
  "TV/TVTimeRuler.swift",
]

func folder(
  _ path: Path,
  phoneOnly: [String],
  televisionOnly: [String] = []
) -> BuildableFolder {
  var filters: [String: Set<PlatformFilter>] = [:]
  for file in phoneOnly { filters[file] = [.ios] }
  for file in televisionOnly { filters[file] = [.tvos] }
  return .folder(path, exceptions: .exceptions([.exception(platformFilters: filters)]))
}

/// Shared by the app and its widget. The name also stands in `SharedSky`.
let sharedSkyEntitlements: [String: Plist.Value] = [
  "com.apple.security.application-groups": ["group.app.muukii.ambientlight"]
]

/// `SkyLightRenderer.cpp` draws the widget's pictures on the CPU.
let skyLightRendererSettings: SettingsDictionary = [
  "SWIFT_OBJC_BRIDGING_HEADER": "$(SRCROOT)/Sources/Sky/SkyLightRenderer.h"
]
/// Without optimization one picture takes seconds. No other C++ is in these targets.
let skyLightRendererDebugSettings: SettingsDictionary = [
  "GCC_OPTIMIZATION_LEVEL": "2"
]

let project = Project(
  name: "AmbientLight",
  organizationName: AppConstants.organizationName,
  settings: .settings(
    base: .base.merging([
      "MARKETING_VERSION": "3.0",
      "CURRENT_PROJECT_VERSION": "11",
    ]),
    configurations: [
      .debug(name: "Debug"),
      .release(name: "Release"),
    ]
  ),
  targets: [
    .target(
      name: "AmbientLight",
      destinations: ambientLightDestinations,
      product: .app,
      bundleId: "app.muukii.ambientlight",
      deploymentTargets: ambientLightDeploymentTargets,
      infoPlist: ambientLightInfoPlist,
      buildableFolders: [
        folder(
          "Sources",
          phoneOnly: phoneOnlySources,
          televisionOnly: televisionOnlySources
        )
      ],
      entitlements: .dictionary(
        sharedSkyEntitlements.merging(["com.apple.developer.weatherkit": true]) { $1 }
      ),
      dependencies: [
        // Forgets its settings, or refuses to open, once files of its container are
        // lost. An Apple TV promises to keep nothing but `UserDefaults`, which is enough
        // for this app.
        .project(target: "MuAppRuntime", path: "../../../Shared", condition: .when([.ios])),
        .target(name: "CalmLightWidget", condition: .when([.ios])),
        .external(name: "BackdropBlur", condition: .when([.ios])),
        .external(name: "GaussianLinearGradient", condition: .when([.ios])),
      ],
      settings: .settings(
        base: .appTarget.merging([
          "ASSETCATALOG_COMPILER_APPICON_NAME": "AmbientLight",
          "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
          // Tuist asks for a launch image once a target has Apple TV, also on iPhone.
          "ASSETCATALOG_COMPILER_LAUNCHIMAGE_NAME": "",
          "MTL_FAST_MATH": "YES",
        ]).merging(skyLightRendererSettings),
        configurations: [
          .debug(name: "Debug", settings: skyLightRendererDebugSettings),
          .release(name: "Release"),
        ]
      )
    ).withLookInside(),
    .target(
      name: "CalmLightWidget",
      destinations: .app,
      product: .appExtension,
      bundleId: "app.muukii.ambientlight.widget",
      deploymentTargets: .app,
      infoPlist: .extendingDefault(with: [
        "CFBundleDisplayName": "Dusklit",
        "CFBundleShortVersionString": "$(MARKETING_VERSION)",
        "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
        "NSExtension": .dictionary([
          "NSExtensionPointIdentifier": "com.apple.widgetkit-extension"
        ]),
      ]),
      // The light itself is the app's own source, so the two cannot drift apart.
      sources: [
        "Sources/Sky/SharedSky.swift",
        "Sources/Sky/SkyComposition.swift",
        "Sources/Sky/SkyEphemeris.swift",
        "Sources/Sky/SkyLightForm.swift",
        "Sources/Sky/SkyLightPicture.swift",
        "Sources/Sky/SkyLightRenderer.cpp",
        "Sources/Sky/SkyMoment.swift",
        "Sources/Sky/SkyPalette.swift",
        "Sources/Sky/SkyPattern.swift",
      ],
      buildableFolders: ["Widget"],
      entitlements: .dictionary(sharedSkyEntitlements),
      settings: .settings(
        base: .base.merging([
          "APPLICATION_EXTENSION_API_ONLY": "YES",
          "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor",
        ]).merging(skyLightRendererSettings),
        configurations: [
          .debug(name: "Debug", settings: skyLightRendererDebugSettings),
          .release(name: "Release"),
        ]
      )
    ),
    .target(
      name: "AmbientLightTests",
      destinations: ambientLightDestinations,
      product: .unitTests,
      bundleId: "app.muukii.ambientlight.tests",
      deploymentTargets: ambientLightDeploymentTargets,
      infoPlist: .default,
      buildableFolders: [
        folder(
          "Tests/AmbientLightTests",
          phoneOnly: ["PosterTests.swift", "ScreenBrightnessTests.swift", "WeatherTests.swift"]
        )
      ],
      dependencies: [
        .target(name: "AmbientLight")
      ],
      settings: .settings(
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
  ]
)
