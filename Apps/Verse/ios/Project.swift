import ProjectDescription
import ProjectDescriptionHelpers

// MARK: - Info.plist

let appInfoPlist: InfoPlist = .extendingDefault(with: [
  "CFBundleShortVersionString": "$(MARKETING_VERSION)",
  "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
  "ITSAppUsesNonExemptEncryption": false,
  "CFBundleDisplayName": "Verse",
  "LSApplicationCategoryType": "public.app-category.education",
  "BGTaskSchedulerPermittedIdentifiers": .array([
    "app.muukii.verse.download",
    "app.muukii.verse.download.*",
  ]),
  "NSMicrophoneUsageDescription":
    "This app uses the microphone for real-time speech transcription.",
  "NSSpeechRecognitionUsageDescription":
    "This app uses speech recognition to convert your voice to text.",
  "UIBackgroundModes": .array(["audio", "processing", "fetch", "remote-notification"]),
  "VerseCloudKitEnvironment": "$(VERSE_CLOUDKIT_ENVIRONMENT)",
  "UILaunchScreen": .dictionary([:]),
  // iPhone stays portrait-only. iPad declares every orientation so the app
  // participates in Split View, Slide Over, and Stage Manager resizing.
  "UISupportedInterfaceOrientations": .array([
    "UIInterfaceOrientationPortrait",
  ]),
  "UISupportedInterfaceOrientations~ipad": .array([
    "UIInterfaceOrientationPortrait",
    "UIInterfaceOrientationPortraitUpsideDown",
    "UIInterfaceOrientationLandscapeLeft",
    "UIInterfaceOrientationLandscapeRight",
  ]),
])

// MARK: - Project

/// Destinations supported by the Verse app target.
///
/// iPhone, iPad, and native macOS.
///
/// The Mac destination is a native AppKit-hosted SwiftUI app, not Mac Catalyst
/// or "Designed for iPad". UIKit-only views have AppKit counterparts behind
/// `#if os(macOS)` adapters.
let verseAppDestinations: Destinations = [.iPhone, .iPad, .mac]

/// Minimum OS versions for Verse's iOS and macOS products.
let verseDeploymentTargets: DeploymentTargets = .multiplatform(
  iOS: "27.0",
  macOS: "26.0"
)

let project = Project(
  name: "Verse",
  organizationName: AppConstants.organizationName,
  settings: .settings(
    base: .base,
    configurations: [
      .debug(name: "Debug"),
      .release(name: "Release"),
    ]
  ),
  targets: [
    // MARK: - Main App Target
    .target(
      name: "Verse",
      destinations: verseAppDestinations,
      product: .app,
      bundleId: "app.muukii.verse",
      deploymentTargets: verseDeploymentTargets,
      infoPlist: appInfoPlist,
      buildableFolders: ["Sources"],
      entitlements: .file(path: "Sources/YouTubeSubtitle.entitlements"),
      dependencies: [
        .project(target: "MuAppRuntime", path: "../../../Shared"),
        // Internal target
        .target(name: "Components"),
        .target(name: "VerseLibrary"),
        .external(name: "CloudKitDataStack"),
        .project(target: "MuComponents", path: "../../../Shared"),
        .project(target: "ChatGPTPlanUI", path: "../../../Shared"),

        // External SPM dependencies
        .external(name: "YouTubeKit"),
        .external(name: "TextSelectionGroup"),
        .external(name: "ObjectEdge"),
        .external(name: "ScrollEdgeEffect"),
        // Touch-only control backed by UIScrollView; macOS uses buttons.
        .external(name: "SwiftUIRingSlider", condition: .when([.ios])),
        .external(name: "TypedIdentifier"),
        // UIKit-only; native macOS loads thumbnails with AsyncImage.
        .external(name: "AsyncMultiplexImage", condition: .when([.ios])),
        .external(name: "AsyncMultiplexImage-Nuke", condition: .when([.ios])),
        .external(name: "StateGraph"),
        .external(name: "Algorithms"),
        .external(name: "ContinuedTaskManager"),
      ],
      settings: .settings(
        base: .appTarget.merging([
          "CODE_SIGN_ENTITLEMENTS[sdk=macosx*]": "Support/Verse-macOS.entitlements",
          "ENABLE_RESOURCE_ACCESS_AUDIO_INPUT[sdk=macosx*]": "YES",
          "ENABLE_USER_SELECTED_FILES[sdk=macosx*]": "readwrite",
          "VERSE_CLOUDKIT_ENVIRONMENT[sdk=iphonesimulator*]": "Development",
        ]),
        configurations: [
          .debug(name: "Debug", settings: [
            "VERSE_CLOUDKIT_ENVIRONMENT": "Development",
            "VERSE_APS_ENVIRONMENT": "development",
            "ENABLE_INCOMING_NETWORK_CONNECTIONS[sdk=macosx*]": "YES",
          ], xcconfig: "xcconfig/Version.xcconfig"),
          .release(name: "Release", settings: ["VERSE_CLOUDKIT_ENVIRONMENT": "Production", "VERSE_APS_ENVIRONMENT": "production"], xcconfig: "xcconfig/Version.xcconfig"),
        ]
      )
    ).withLookInside(),

    .target(
      name: "VerseLibrary",
      destinations: verseAppDestinations,
      product: .staticFramework,
      bundleId: "app.muukii.verse.Library",
      deploymentTargets: verseDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Library"],
      dependencies: [
        .external(name: "CloudKitData"),
        .external(name: "CloudKitDataStack"),
        .external(name: "TypedIdentifier"),
      ],
      settings: .settings(base: .frameworkTarget)
    ),
    .target(
      name: "VerseLibraryTests",
      destinations: verseAppDestinations,
      product: .unitTests,
      bundleId: "app.muukii.verse.LibraryTests",
      deploymentTargets: verseDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Tests/VerseLibraryTests"],
      dependencies: [.target(name: "VerseLibrary")]
    ),
    // MARK: - Components Framework Target
    .target(
      name: "Components",
      destinations: verseAppDestinations,
      product: .staticFramework,
      bundleId: "app.muukii.Components",
      deploymentTargets: verseDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Components"],
      dependencies: [],
      settings: .settings(
        base: .frameworkTarget,
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
    // MARK: - Main App Tests
    .target(
      name: "VerseTests",
      destinations: [.iPhone],
      product: .unitTests,
      bundleId: "app.muukii.verse.Tests",
      // iPhone only, so it cannot take the multiplatform targets. Must not be
      // lower than the app it imports.
      deploymentTargets: .iOS("27.0"),
      infoPlist: .default,
      buildableFolders: ["Tests/VerseTests"],
      dependencies: [
        .target(name: "Verse"),
      ],
      settings: .settings(
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
    // MARK: - Main App UI Tests
    .target(
      name: "VerseUITests",
      destinations: verseAppDestinations,
      product: .uiTests,
      bundleId: "app.muukii.verse.UITests",
      deploymentTargets: verseDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Tests/VerseUITests"],
      dependencies: [
        .target(name: "Verse"),
      ],
      settings: .settings(
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release"),
        ]
      )
    ),
  ],
  schemes: [
    .scheme(
      name: "VerseLibrary",
      shared: true,
      buildAction: .buildAction(targets: ["VerseLibrary"]),
      testAction: .targets([.testableTarget(target: "VerseLibraryTests")])
    ),
    .scheme(
      name: "VerseUITests",
      shared: true,
      buildAction: .buildAction(targets: ["VerseUITests"]),
      testAction: .targets([
        .testableTarget(target: "VerseUITests"),
      ])
    ),
    .scheme(
      name: "VerseTests",
      shared: true,
      buildAction: .buildAction(targets: ["VerseTests"]),
      testAction: .targets([
        .testableTarget(
          target: "VerseTests",
          parallelization: .swiftTestingOnly
        ),
      ])
    ),
  ]
)
