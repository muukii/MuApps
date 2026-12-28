import ProjectDescription
import ProjectDescriptionHelpers

let project = Project(
  name: "AudioTimelinePlayground",
  organizationName: AppConstants.organizationName,
  settings: .settings(base: .base),
  targets: [
    .target(
      name: "AudioTimelinePlayground",
      destinations: .app,
      product: .app,
      bundleId: "app.muukii.audiotimeline-playground",
      deploymentTargets: .app,
      infoPlist: .extendingDefault(with: [
        "CFBundleDisplayName": "AudioTimeline Playground",
        "ITSAppUsesNonExemptEncryption": false,
        "NSMicrophoneUsageDescription": "Record your voice onto the same timeline as the reference audio.",
        "UILaunchScreen": .dictionary([:]),
        "UIFileSharingEnabled": true,
        "LSSupportsOpeningDocumentsInPlace": true,
      ]),
      buildableFolders: ["Sources/AudioTimelinePlayground"],
      dependencies: [
        .external(name: "AudioTimeline"),
      ],
      settings: .settings(base: SettingsDictionary.appTarget.merging([
        "ASSETCATALOG_COMPILER_APPICON_NAME": "",
        "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "",
      ]))
    ).withLookInside(),
    .target(
      name: "AudioTimelinePlaygroundTests",
      destinations: .app,
      product: .unitTests,
      bundleId: "app.muukii.audiotimeline-playground.tests",
      deploymentTargets: .app,
      infoPlist: .default,
      sources: ["Tests/AudioTimelinePlaygroundTests/**"],
      dependencies: [
        .target(name: "AudioTimelinePlayground"),
      ],
      settings: .settings(base: .base)
    ),
  ]
)
