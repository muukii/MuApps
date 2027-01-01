import ProjectDescription
import ProjectDescriptionHelpers

let project = Project(
  name: "Mood",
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
      name: "Mood",
      destinations: [.iPhone],
      product: .app,
      bundleId: "app.muukii.mood",
      deploymentTargets: .app,
      infoPlist: .extendingDefault(with: [
        "CFBundleDisplayName": "Mood",
        "CFBundleShortVersionString": "$(MARKETING_VERSION)",
        "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
        "ITSAppUsesNonExemptEncryption": false,
        "LSApplicationCategoryType": "public.app-category.photo-video",
        "NSCameraUsageDescription":
          "Mood uses the camera to record video and capture photos from video frames.",
        "NSMicrophoneUsageDescription":
          "Mood records sound with your videos when you turn on the microphone.",
        "NSPhotoLibraryAddUsageDescription":
          "Mood saves photos, original videos, and videos with your chosen Look to Photos.",
        "UILaunchScreen": .dictionary([:]),
        "UISupportedInterfaceOrientations": .array([
          "UIInterfaceOrientationPortrait"
        ]),
      ]),
      resources: [
        "Icon.icon",
        .folderReference(path: "Resources/Looks"),
      ],
      buildableFolders: ["Sources/Mood"],
      dependencies: [
        .project(target: "FargCamera", path: "../../Farg/ios"),
        .project(target: "MuAppRuntime", path: "../../../Shared"),
      ],
      settings: .settings(
        base: .appTarget.merging([
          "ASSETCATALOG_COMPILER_APPICON_NAME": "Icon",
          "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "",
        ]),
        configurations: [
          .debug(name: "Debug", xcconfig: "xcconfig/Version.xcconfig"),
          .release(name: "Release", xcconfig: "xcconfig/Version.xcconfig"),
        ]
      )
    ).withLookInside(),
    .target(
      name: "MoodTests",
      destinations: [.iPhone],
      product: .unitTests,
      bundleId: "app.muukii.mood.Tests",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Tests/MoodTests"],
      dependencies: [
        .target(name: "Mood"),
        .project(target: "FargCamera", path: "../../Farg/ios"),
        .project(target: "FargMedia", path: "../../Farg/ios"),
        .external(name: "Camera"),
        .external(name: "BrightroomParametric"),
      ],
      settings: .settings(
        base: [
          "OTHER_SWIFT_FLAGS": "$(inherited) -package-name Farg"
        ],
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
  ],
  schemes: [
    .scheme(
      name: "MoodTests",
      shared: true,
      buildAction: .buildAction(targets: ["MoodTests"]),
      testAction: .targets([
        .testableTarget(target: "MoodTests", parallelization: .swiftTestingOnly)
      ])
    )
  ]
)
