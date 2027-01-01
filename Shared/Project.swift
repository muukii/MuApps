import ProjectDescription
import ProjectDescriptionHelpers

// 共有モジュールをまとめて置く Project。
//
// モジュール追加手順:
//   1. Shared/<ModuleName>/ にディレクトリを作り Swift ソースを置く
//   2. 下の targets 配列に .target(...) を追加 (MuDesignSystem を参考に)
//   3. 使いたいアプリの Project.swift に依存を追加:
//        .project(target: "<ModuleName>", path: "../../../Shared") // "../../Shared" from Experiments
//   4. `tuist generate` で反映

let project = Project(
  name: "Shared",
  organizationName: AppConstants.organizationName,
  settings: .settings(
    base: .base,
    configurations: [
      .debug(name: "Debug"),
      .debug(name: "DebugProduction"),
      .release(name: "Release"),
    ]
  ),
  targets: [
    .target(
      name: "MuAppRuntime",
      destinations: [.iPhone, .iPad, .mac],
      product: .staticFramework,
      bundleId: "app.muukii.shared.appruntime",
      deploymentTargets: .multiplatform(iOS: "26.1", macOS: "26.0"),
      infoPlist: .default,
      buildableFolders: ["MuAppRuntime"],
      dependencies: [.external(name: "Containerization")],
      settings: .settings(base: .frameworkTarget)
    ),
    .target(
      name: "MuAppRuntimeTests",
      destinations: [.iPhone, .iPad, .mac],
      product: .unitTests,
      bundleId: "app.muukii.shared.appruntime.tests",
      deploymentTargets: .multiplatform(iOS: "26.1", macOS: "26.0"),
      infoPlist: .default,
      buildableFolders: ["Tests/MuAppRuntimeTests"],
      dependencies: [.target(name: "MuAppRuntime")]
    ),
    .target(
      name: "PokerDesignSystem",
      destinations: [.iPhone, .iPad, .mac],
      product: .staticFramework,
      bundleId: "app.muukii.shared.pokerdesignsystem",
      deploymentTargets: .multiplatform(iOS: "26.1", macOS: "26.0"),
      infoPlist: .default,
      buildableFolders: ["PokerDesignSystem"],
      dependencies: [],
      settings: .settings(base: .frameworkTarget)
    ),
    .target(
      name: "PokerDesignSystemTests",
      destinations: [.iPhone, .iPad, .mac],
      product: .unitTests,
      bundleId: "app.muukii.shared.pokerdesignsystem.tests",
      deploymentTargets: .multiplatform(iOS: "26.1", macOS: "26.0"),
      infoPlist: .default,
      buildableFolders: ["Tests/PokerDesignSystemTests"],
      dependencies: [.target(name: "PokerDesignSystem")]
    ),
    .target(
      name: "ChatGPTPlan",
      destinations: [.iPhone, .iPad, .mac],
      product: .staticFramework,
      bundleId: "app.muukii.shared.chatgptplan",
      deploymentTargets: .multiplatform(iOS: "26.1", macOS: "26.0"),
      infoPlist: .default,
      buildableFolders: ["ChatGPTPlan"],
      dependencies: [],
      settings: .settings(base: .frameworkTarget)
    ),
    .target(
      name: "ChatGPTPlanUI",
      destinations: [.iPhone, .iPad, .mac],
      product: .staticFramework,
      bundleId: "app.muukii.shared.chatgptplanui",
      deploymentTargets: .multiplatform(iOS: "26.1", macOS: "26.0"),
      infoPlist: .default,
      buildableFolders: ["ChatGPTPlanUI"],
      dependencies: [.target(name: "ChatGPTPlan")],
      settings: .settings(base: .frameworkTarget)
    ),
    .target(
      name: "ChatGPTPlanTests",
      destinations: [.iPhone, .iPad, .mac],
      product: .unitTests,
      bundleId: "app.muukii.shared.chatgptplan.tests",
      deploymentTargets: .multiplatform(iOS: "26.1", macOS: "26.0"),
      infoPlist: .default,
      buildableFolders: ["Tests/ChatGPTPlanTests"],
      dependencies: [.target(name: "ChatGPTPlan")]
    ),
    .target(
      name: "MuComponents",
      destinations: [.iPhone, .iPad, .mac],
      product: .staticFramework,
      bundleId: "app.muukii.shared.components",
      deploymentTargets: .multiplatform(
        iOS: "26.1",
        macOS: "26.0"
      ),
      infoPlist: .default,
      buildableFolders: ["MuComponents"],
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
      name: "MuDesignSystem",
      destinations: [.iPhone, .iPad, .mac],
      product: .staticFramework,
      bundleId: "app.muukii.shared.designsystem",
      deploymentTargets: .multiplatform(
        iOS: "26.1",
        macOS: "26.0"
      ),
      infoPlist: .default,
      buildableFolders: ["MuDesignSystem"],
      dependencies: [],
      settings: .settings(
        base: .frameworkTarget,
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
  ]
)
