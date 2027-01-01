import ProjectDescription
import ProjectDescriptionHelpers

let project = Project(
  name: "ChatGPTPlanDemo",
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
      name: "ChatGPTPlanDemo",
      destinations: [.iPhone, .iPad, .mac],
      product: .app,
      bundleId: "app.muukii.chatgptplandemo",
      deploymentTargets: .multiplatform(iOS: "26.1", macOS: "26.0"),
      infoPlist: .extendingDefault(with: [
        "CFBundleDisplayName": "ChatGPT Demo",
        "ITSAppUsesNonExemptEncryption": false,
        "LSApplicationCategoryType": "public.app-category.utilities",
        "UILaunchScreen": .dictionary([:]),
      ]),
      buildableFolders: ["Sources"],
      dependencies: [
        .project(target: "ChatGPTPlanUI", path: "../../Shared"),
      ],
      settings: .settings(
        base: .appTarget.merging([
          // The browser returns the sign-in result to a temporary loopback listener.
          "ENABLE_INCOMING_NETWORK_CONNECTIONS[sdk=macosx*]": "YES",
        ]),
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ).withLookInside()
  ]
)
