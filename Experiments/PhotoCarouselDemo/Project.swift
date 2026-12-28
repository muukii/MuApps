import ProjectDescription
import ProjectDescriptionHelpers

let project = Project(
  name: "PhotoCarouselDemo",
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
      name: "PhotoCarouselDemo",
      destinations: .app,
      product: .app,
      bundleId: "app.muukii.photocarouseldemo",
      deploymentTargets: .app,
      infoPlist: .extendingDefault(with: [
        "CFBundleDisplayName": "Carousel",
        "ITSAppUsesNonExemptEncryption": false,
        "LSApplicationCategoryType": "public.app-category.utilities",
        "UILaunchScreen": .dictionary([:]),
      ]),
      resources: [
        "../../submodules/Brightroom/Dev/Bundle/Images/gaku.jpeg",
        "../../submodules/Brightroom/Dev/Bundle/Images/orientation_up.HEIC",
        "../../submodules/Brightroom/Dev/Bundle/Images/nasa.jpg",
      ],
      buildableFolders: ["Sources"],
      dependencies: [
        .project(target: "MuComponents", path: "../../Shared"),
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
