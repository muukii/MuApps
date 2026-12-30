import ProjectDescription
import ProjectDescriptionHelpers

/// Property-list values owned by the Fil application target.
let appInfoPlist: InfoPlist = .extendingDefault(with: [
  "CFBundleDisplayName": "Fil",
  // The app target injects these values from `xcconfig/Version.xcconfig`.
  "CFBundleShortVersionString": "$(MARKETING_VERSION)",
  "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
  "ITSAppUsesNonExemptEncryption": false,
  "LSApplicationCategoryType": "public.app-category.photography",
  "NSCameraUsageDescription":
    "Fil uses the camera to capture Apple ProRAW photos.",
  "NSPhotoLibraryAddUsageDescription":
    "Fil saves the photos you capture to your photo library.",
  "UILaunchScreen": .dictionary([:]),
  // The capture screen stays portrait; captured photos still record the
  // physical orientation through the capture rotation coordinator.
  "UISupportedInterfaceOrientations": .array([
    "UIInterfaceOrientationPortrait"
  ]),
])

let project = Project(
  name: "Fil",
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
      name: "FilCamera",
      destinations: [.iPhone],
      product: .framework,
      bundleId: "app.muukii.fil.FilCamera",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Sources/FilCamera"],
      dependencies: [
        .external(name: "BrightroomParametric"),
        .external(name: "BrightroomGradingKit"),
        .external(name: "Camera"),
        .sdk(name: "Photos", type: .framework),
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
      name: "FilCameraTests",
      destinations: [.iPhone],
      product: .unitTests,
      bundleId: "app.muukii.fil.FilCameraTests",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Tests/FilCameraTests"],
      dependencies: [
        .target(name: "FilCamera")
      ],
      settings: .settings(
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
    .target(
      name: "Fil",
      destinations: [.iPhone],
      product: .app,
      bundleId: "app.muukii.fil",
      deploymentTargets: .app,
      infoPlist: appInfoPlist,
      buildableFolders: ["Sources/Fil"],
      dependencies: [
        .project(target: "MuAppRuntime", path: "../../../Shared"),
        .target(name: "FilCamera"),
        .external(name: "Camera"),
        .project(target: "MuComponents", path: "../../../Shared"),
      ],
      settings: .settings(
        base: .appTarget,
        configurations: [
          .debug(name: "Debug", xcconfig: "xcconfig/Version.xcconfig"),
          .release(name: "Release", xcconfig: "xcconfig/Version.xcconfig"),
        ]
      )
    ).withLookInside(),
  ],
  schemes: [
    .scheme(
      name: "FilCameraTests",
      shared: true,
      buildAction: .buildAction(targets: ["FilCameraTests"]),
      testAction: .targets([
        .testableTarget(
          target: "FilCameraTests",
          parallelization: .swiftTestingOnly
        )
      ])
    )
  ]
)
