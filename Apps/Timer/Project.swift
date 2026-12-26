import ProjectDescription
import ProjectDescriptionHelpers

let project = Project(
  name: "Timer",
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
      name: "Timer",
      destinations: .app,
      product: .app,
      bundleId: "app.muukii.timer",
      deploymentTargets: .app,
      infoPlist: .extendingDefault(with: [
        "CFBundleDisplayName": "Timer",
        "ITSAppUsesNonExemptEncryption": false,
        "LSApplicationCategoryType": "public.app-category.utilities",
        "UILaunchScreen": .dictionary([:]),
        "UIUserInterfaceStyle": "Dark",
      ]),
      buildableFolders: ["Sources/Timer"],
      dependencies: [],
      settings: .settings(
        base: .appTarget.merging([
          "ASSETCATALOG_COMPILER_APPICON_NAME": "",
          "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "",
        ])
      )
    ),
    .target(
      name: "TimerTests",
      destinations: .app,
      product: .unitTests,
      bundleId: "app.muukii.timer.tests",
      deploymentTargets: .app,
      infoPlist: .default,
      buildableFolders: ["Tests/TimerTests"],
      dependencies: [.target(name: "Timer")]
    ),
  ],
  schemes: [
    .scheme(
      name: "Timer",
      shared: true,
      buildAction: .buildAction(targets: ["Timer"]),
      testAction: .targets(["TimerTests"])
    )
  ]
)
