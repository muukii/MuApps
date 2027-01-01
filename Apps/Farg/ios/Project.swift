import ProjectDescription
import ProjectDescriptionHelpers

/// Property-list values owned by the Färg application target.
let appInfoPlist: InfoPlist = .extendingDefault(with: [
  "BGTaskSchedulerPermittedIdentifiers": .array([
    "app.muukii.farg.export.*"
  ]),
  "CFBundleDisplayName": "Färg",
  // Keep the visible product name while giving system app search an
  // accent-free bundle name that matches the spelling people may type.
  "CFBundleName": "Farg",
  // The app target injects these values from `xcconfig/Version.xcconfig`.
  "CFBundleShortVersionString": "$(MARKETING_VERSION)",
  "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
  "ITSAppUsesNonExemptEncryption": false,
  "LSApplicationCategoryType": "public.app-category.photo-video",
  "NSCameraUsageDescription":
    "Färg uses the camera to record video and capture photos from video frames.",
  "NSMicrophoneUsageDescription":
    "Färg records sound with the clips you capture in its camera.",
  "NSPhotoLibraryAddUsageDescription":
    "Färg saves camera photos, original clips, and graded videos to your photo library.",
  "NSPhotoLibraryUsageDescription":
    "Färg reads videos and preview sample images you choose so you can evaluate a LUT and export.",
  "UILaunchScreen": .dictionary([:]),
  "UISupportedInterfaceOrientations": .array([
    "UIInterfaceOrientationPortrait"
  ]),
])

// The app, its tests and the two frameworks share package-scoped Swift APIs.
// Mood sees only the public camera entry point.
let fargPackage: SettingsDictionary = [
  "OTHER_SWIFT_FLAGS": "$(inherited) -package-name Farg"
]
let featureSettings = SettingsDictionary.frameworkTarget.merging(fargPackage).merging([
  "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor"
])

let project = Project(
  name: "Farg",
  organizationName: AppConstants.organizationName,
  settings: .settings(
    base: .base,
    configurations: [
      .debug(name: "Debug"),
      .release(name: "Release"),
    ]
  ),
  targets: [
    .target(
      name: "FargStabilization",
      destinations: [.iPhone],
      product: .framework,
      bundleId: "app.muukii.farg.Stabilization",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Sources/FargStabilization"],
      dependencies: [
        .sdk(name: "AVFoundation", type: .framework),
        .sdk(name: "CoreImage", type: .framework),
        .sdk(name: "CoreVideo", type: .framework),
        .sdk(name: "VideoToolbox", type: .framework),
      ],
      settings: .settings(
        base: .frameworkTarget,
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
    .target(
      name: "FargStabilizationTests",
      destinations: [.iPhone],
      product: .unitTests,
      bundleId: "app.muukii.farg.StabilizationTests",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Tests/FargStabilizationTests"],
      dependencies: [
        .target(name: "FargStabilization")
      ],
      settings: .settings(
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
    .target(
      name: "FargMotionBlur",
      destinations: [.iPhone],
      product: .framework,
      bundleId: "app.muukii.farg.MotionBlur",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Sources/FargMotionBlur"],
      dependencies: [
        .sdk(name: "AVFoundation", type: .framework),
        .sdk(name: "CoreImage", type: .framework),
        .sdk(name: "VideoToolbox", type: .framework),
      ],
      settings: .settings(
        base: .frameworkTarget,
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
    .target(
      name: "FargMotionBlurTests",
      destinations: [.iPhone],
      product: .unitTests,
      bundleId: "app.muukii.farg.MotionBlurTests",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Tests/FargMotionBlurTests"],
      dependencies: [
        .target(name: "FargMotionBlur")
      ],
      settings: .settings(
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
    .target(
      name: "ToneCurveUI",
      destinations: [.iPhone],
      product: .staticFramework,
      bundleId: "app.muukii.farg.ToneCurveUI",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Sources/ToneCurveUI"],
      dependencies: [
        .external(name: "BrightroomParametric"),
        .project(target: "MuDesignSystem", path: "../../../Shared"),
      ],
      settings: .settings(
        base: .frameworkTarget,
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
    .target(
      name: "ToneCurveUITests",
      destinations: [.iPhone],
      product: .unitTests,
      bundleId: "app.muukii.farg.ToneCurveUITests",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Tests/ToneCurveUITests"],
      dependencies: [
        .external(name: "BrightroomParametric"),
        .target(name: "ToneCurveUI"),
      ],
      settings: .settings(
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
    .target(
      name: "FargMedia",
      destinations: [.iPhone],
      product: .framework,
      bundleId: "app.muukii.farg.Media",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Sources/FargMedia"],
      dependencies: [
        .target(name: "FargMotionBlur"),
        .target(name: "FargStabilization"),
        .external(name: "BrightroomParametric"),
      ],
      settings: .settings(
        base: featureSettings.merging([
          // Both Metal sources contain Core Image kernels.
          "MTL_COMPILER_FLAGS": "-fcikernel",
          "MTLLINKER_FLAGS": "-fcikernel",
        ]),
        configurations: [.debug(name: "Debug"), .release(name: "Release")]
      )
    ),
    .target(
      name: "FargCamera",
      destinations: [.iPhone],
      product: .framework,
      bundleId: "app.muukii.farg.Camera",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Sources/FargCamera"],
      dependencies: [
        .target(name: "FargMedia"),
        .target(name: "FargMotionBlur"),
        .external(name: "Camera"),
      ],
      settings: .settings(
        base: featureSettings,
        configurations: [.debug(name: "Debug"), .release(name: "Release")]
      )
    ),
    .target(
      name: "Farg",
      destinations: [.iPhone],
      product: .app,
      bundleId: "app.muukii.farg",
      deploymentTargets: .app,
      infoPlist: appInfoPlist,
      resources: [
        "Icon.icon",
        "Resources/**",
      ],
      buildableFolders: ["Sources/Farg"],
      entitlements: .dictionary([
        // Core Image rendering continues on the GPU while the export task is
        // running after the app leaves the foreground.
        "com.apple.developer.background-tasks.continued-processing.gpu": true
      ]),
      dependencies: [
        .target(name: "FargCamera"),
        .target(name: "FargMedia"),
        .project(target: "MuAppRuntime", path: "../../../Shared"),
        .target(name: "FargMotionBlur"),
        .target(name: "FargStabilization"),
        .external(name: "BrightroomParametric"),
        .target(name: "ToneCurveUI"),
        .project(target: "MuComponents", path: "../../../Shared"),
        .external(name: "StateGraph"),
        .external(name: "ContinuedTaskManager"),
        .external(name: "Camera"),
        .external(name: "MuUI"),
      ],
      settings: .settings(
        base: .appTarget.merging(fargPackage).merging([
          "ASSETCATALOG_COMPILER_APPICON_NAME": "Icon",
        ]),
        configurations: [
          .debug(name: "Debug", xcconfig: "xcconfig/Version.xcconfig"),
          .release(name: "Release", xcconfig: "xcconfig/Version.xcconfig"),
        ]
      )
    ).withLookInside(),
    .target(
      name: "FargTests",
      destinations: [.iPhone],
      product: .unitTests,
      bundleId: "app.muukii.farg.Tests",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Tests/FargTests"],
      dependencies: [
        .target(name: "Farg"),
        .target(name: "FargCamera"),
        .target(name: "FargMedia"),
        .target(name: "FargMotionBlur"),
        .target(name: "FargStabilization"),
        .external(name: "BrightroomParametric"),
        .external(name: "Camera"),
        .target(name: "ToneCurveUI"),
      ],
      settings: .settings(
        base: fargPackage,
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
  ],
  schemes: [
    .scheme(
      name: "FargStabilizationTests",
      shared: true,
      buildAction: .buildAction(targets: ["FargStabilizationTests"]),
      testAction: .targets([
        .testableTarget(
          target: "FargStabilizationTests",
          parallelization: .swiftTestingOnly
        )
      ])
    ),
    .scheme(
      name: "FargMotionBlurTests",
      shared: true,
      buildAction: .buildAction(targets: ["FargMotionBlurTests"]),
      testAction: .targets([
        .testableTarget(
          target: "FargMotionBlurTests",
          parallelization: .swiftTestingOnly
        )
      ])
    ),
    .scheme(
      name: "ToneCurveUITests",
      shared: true,
      buildAction: .buildAction(targets: ["ToneCurveUITests"]),
      testAction: .targets([
        .testableTarget(
          target: "ToneCurveUITests",
          parallelization: .swiftTestingOnly
        )
      ])
    ),
    .scheme(
      name: "FargTests",
      shared: true,
      buildAction: .buildAction(targets: ["FargTests"]),
      testAction: .targets([
        .testableTarget(
          target: "FargTests",
          parallelization: .swiftTestingOnly
        )
      ])
    ),
  ]
)
