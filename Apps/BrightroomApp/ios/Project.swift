import ProjectDescription
import ProjectDescriptionHelpers

/// Brightroom, a native macOS photo editor on the open-source Brightroom
/// engine (`submodules/Brightroom`).
///
/// The editor's product code lives in this project; components general enough
/// for the library belong in Brightroom.
let project = Project(
  name: "BrightroomApp",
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
      name: "BrightroomApp",
      destinations: [.mac],
      product: .app,
      bundleId: "app.muukii.brightroom",
      // The same floor as Verse, MuApps' other native macOS app.
      deploymentTargets: .macOS("26.0"),
      infoPlist: .extendingDefault(with: [
        "CFBundleName": "Brightroom",
        "CFBundleDisplayName": "Brightroom",
        "ITSAppUsesNonExemptEncryption": false,
        "LSApplicationCategoryType": "public.app-category.photography",
      ]),
      buildableFolders: ["Sources"],
      dependencies: [
        .project(target: "MuAppRuntime", path: "../../../Shared"),
        .external(name: "BrightroomEngine"),
        .external(name: "BrightroomParametric"),
        .external(name: "BrightroomUI"),
      ],
      settings: .settings(
        base: .appTarget,
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ).withLookInside()
  ]
)
