import ProjectDescription
import ProjectDescriptionHelpers

let project = Project(
  name: "ViewfinderLab",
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
      name: "ViewfinderLab",
      // The Mac destination is a native app: AVFoundation capture runs there too.
      destinations: [.iPhone, .iPad, .mac],
      product: .app,
      bundleId: "app.muukii.viewfinderlab",
      deploymentTargets: .multiplatform(
        iOS: "26.1",
        macOS: "26.0"
      ),
      infoPlist: .extendingDefault(with: [
        "CFBundleDisplayName": "ViewfinderLab",
        "ITSAppUsesNonExemptEncryption": false,
        "LSApplicationCategoryType": "public.app-category.developer-tools",
        "NSCameraUsageDescription":
          "ViewfinderLab uses the camera to try the Viewfinder package.",
        "UILaunchScreen": .dictionary([:]),
      ]),
      buildableFolders: ["Sources"],
      dependencies: [
        .external(name: "Viewfinder"),
      ],
      settings: .settings(
        base: .appTarget.merging([
          // The app sandbox is on for every app target, so the Mac build needs the
          // camera entitlement (com.apple.security.device.camera).
          "ENABLE_RESOURCE_ACCESS_CAMERA[sdk=macosx*]": "YES",
        ]),
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    )
  ]
)
