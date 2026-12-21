import ProjectDescription
import ProjectDescriptionHelpers

let configurations: [Configuration] = [
  .debug(name: "Debug"),
  .release(name: "Release"),
]

/// The macOS floor of the app and its modules: the same as Verse, MuApps'
/// other native macOS app.
let deploymentTargets: DeploymentTargets = .macOS("26.0")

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
    configurations: configurations
  ),
  targets: [
    .target(
      name: "BrightroomApp",
      destinations: [.mac],
      product: .app,
      bundleId: "app.muukii.brightroom",
      deploymentTargets: deploymentTargets,
      infoPlist: .extendingDefault(with: [
        "CFBundleName": "Brightroom",
        "CFBundleDisplayName": "Brightroom",
        "ITSAppUsesNonExemptEncryption": false,
        "LSApplicationCategoryType": "public.app-category.photography",
      ]),
      resources: ["Resources/BrightroomApp/**"],
      buildableFolders: ["Sources/BrightroomApp"],
      dependencies: [
        .target(name: "PhotoEditor"),
        .external(name: "BrightroomEngine"),
        .external(name: "BrightroomParametric"),
        .external(name: "BrightroomUI"),
      ],
      settings: .settings(
        base: .appTarget,
        configurations: configurations
      )
    ),
    // The editor, built on Brightroom's public API. It must be static:
    // BrightroomEngine and BrightroomUI are static products, so a dynamic
    // PhotoEditor would hold a second copy of them beside the app's, and the
    // SwiftUI environment keys BrightroomUI declares (the canvas registry, the
    // adjustment rendering) would split between the copies. StateGraph, which
    // keeps process-wide state, is a dynamic framework already, and so is
    // BrightroomGradingKit, whose kernels compile only in a framework
    // (`Tuist/Package.swift`).
    //
    // `.frameworkTarget` keeps the default actor isolation nonisolated, the
    // setting the editor was written under in BrightroomUI; the app target's
    // MainActor default would change the code's meaning.
    .target(
      name: "PhotoEditor",
      destinations: [.mac],
      product: .staticFramework,
      bundleId: "app.muukii.brightroom.PhotoEditor",
      deploymentTargets: deploymentTargets,
      infoPlist: .default,
      resources: ["Resources/PhotoEditor/**"],
      buildableFolders: ["Sources/PhotoEditor"],
      dependencies: [
        .external(name: "BrightroomEngine"),
        .external(name: "BrightroomGradingKit"),
        .external(name: "BrightroomParametric"),
        .external(name: "BrightroomUI"),
        .external(name: "StateGraph"),
      ],
      settings: .settings(
        base: .frameworkTarget,
        configurations: configurations
      )
    ),
    .target(
      name: "PhotoEditorTests",
      destinations: [.mac],
      product: .unitTests,
      bundleId: "app.muukii.brightroom.PhotoEditorTests",
      deploymentTargets: deploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Tests/PhotoEditorTests"],
      dependencies: [
        .target(name: "PhotoEditor"),
        .external(name: "BrightroomEngine"),
        .external(name: "BrightroomGradingKit"),
        .external(name: "BrightroomParametric"),
        .external(name: "BrightroomUI"),
      ],
      settings: .settings(configurations: configurations)
    ),
  ],
  schemes: [
    .scheme(
      name: "PhotoEditorTests",
      shared: true,
      buildAction: .buildAction(targets: ["PhotoEditorTests"]),
      testAction: .targets([
        // One test at a time: window tests contend for key status, the first
        // responder and local event monitors. Xcode reads this setting;
        // `-parallel-testing-enabled NO` reaches only the command line.
        .testableTarget(
          target: "PhotoEditorTests",
          parallelization: .disabled
        )
      ])
    )
  ]
)
