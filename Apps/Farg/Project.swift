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
  "NSPhotoLibraryAddUsageDescription":
    "Färg saves the exported video to your photo library.",
  "NSPhotoLibraryUsageDescription":
    "Färg reads videos and preview sample images you choose so you can evaluate a LUT and export.",
  "UILaunchScreen": .dictionary([:]),
  "UISupportedInterfaceOrientations": .array([
    "UIInterfaceOrientationPortrait"
  ]),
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
      name: "ToneCurveCore",
      destinations: [.iPhone],
      product: .staticFramework,
      bundleId: "app.muukii.farg.ToneCurveCore",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Sources/ToneCurveCore"],
      dependencies: [],
      settings: .settings(
        base: .frameworkTarget,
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
        .target(name: "ToneCurveCore"),
        .project(target: "MuDesignSystem", path: "../../Shared"),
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
      name: "ToneCurveCoreTests",
      destinations: [.iPhone],
      product: .unitTests,
      bundleId: "app.muukii.farg.ToneCurveCoreTests",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Tests/ToneCurveCoreTests"],
      dependencies: [
        .target(name: "ToneCurveCore")
      ],
      settings: .settings(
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
        .target(name: "ToneCurveCore"),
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
        .target(name: "FargMotionBlur"),
        .target(name: "FargStabilization"),
        .target(name: "ToneCurveCore"),
        .target(name: "ToneCurveUI"),
        .project(target: "MuComponents", path: "../../Shared"),
        .external(name: "BrightroomParametric"),
        .external(name: "StateGraph"),
      ],
      settings: .settings(
        base: .appTarget.merging([
          "ASSETCATALOG_COMPILER_APPICON_NAME": "Icon",
          // Every Farg Metal entry point is a plain Core Image export. Do not
          // mix `[[stitchable]]` functions into this flagged library: general
          // kernels need the Core Image standard library in both phases.
          "MTL_COMPILER_FLAGS": "-fcikernel",
          "MTLLINKER_FLAGS": "-fcikernel",
        ]),
        configurations: [
          .debug(name: "Debug", xcconfig: "xcconfig/Version.xcconfig"),
          .release(name: "Release", xcconfig: "xcconfig/Version.xcconfig"),
        ]
      )
    ),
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
        .target(name: "FargMotionBlur"),
        .target(name: "FargStabilization"),
        .target(name: "ToneCurveCore"),
        .target(name: "ToneCurveUI"),
        .external(name: "BrightroomParametric"),
      ],
      settings: .settings(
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
      name: "ToneCurveCoreTests",
      shared: true,
      buildAction: .buildAction(targets: ["ToneCurveCoreTests"]),
      testAction: .targets([
        .testableTarget(
          target: "ToneCurveCoreTests",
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
