import ProjectDescription
import ProjectDescriptionHelpers

/// Whether the generated Tinycurve project contains the development-only
/// Reveal package, embedded product, and Bonjour service declaration.
///
/// Ordinary developer generation enables Reveal. Distribution generation must
/// set `TUIST_TINYCURVE_INCLUDE_REVEAL=false` so the generated project has no
/// dependency on the package product or its runtime framework.
let isTinycurveRevealEnabled = Environment.tinycurveIncludeReveal.getBoolean(default: true)

/// External package products linked only by a Reveal-enabled Tinycurve app.
/// The package version and resolution remain centralized in `Tuist/Package.swift`.
let journalDevelopmentDependencies: [TargetDependency] =
  isTinycurveRevealEnabled
  ? [
    // Reveal 59 declares macOS support in its package manifest, but its binary
    // XCFramework has no native macOS slice. Keep inspection tooling on iOS.
    .external(
      name: "RevealSDK",
      condition: .when([.ios])
    )
  ]
  : []

/// Compile and link dependencies required by the sources under `Sources/Journal`.
///
/// `Tinycurve` and `TinycurveStorybook` compile the same app-owned UI sources.
/// Keeping their source dependency boundary shared prevents the development
/// catalog from relying on transitive or implicit links that differ from the app.
let journalAppSourceDependencies: [TargetDependency] = [
  .sdk(name: "AVFoundation", type: .framework),
  .sdk(name: "CloudKit", type: .framework),
  .sdk(name: "LinkPresentation", type: .framework),
  .sdk(name: "MapKit", type: .framework),
  .sdk(name: "Photos", type: .framework),
  .sdk(name: "PhotosUI", type: .framework),
  .sdk(name: "SharedWithYou", type: .framework),
  .sdk(name: "UserNotifications", type: .framework),
  .external(name: "ScrollEdgeEffect"),
  // The package's gesture bridge is UIKit-only. Native macOS uses the
  // local AppKit/SwiftUI compatibility modifier in the Tinycurve target.
  .external(
    name: "SwiftUISnapDraggingModifier",
    condition: .when([.ios])
  ),
  .external(name: "NextGrowingTextViewSwiftUI"),
  .external(name: "Algorithms"),
  .external(name: "TypedIdentifier"),
  .target(name: "AppUIComponents"),
  .target(name: "JournalIntents"),
  .target(name: "JournalVault"),
  .target(name: "MuColor"),
  .target(name: "MuHaptics"),
  .target(name: "CapturePhoto"),
  // Profile-photo authoring is an iPhone/iPad-only development feature.
  // Native macOS has no Profile destination or crop dependency.
  .target(name: "ImageCropper", condition: .when([.ios])),
  .target(name: "CaptureDoodle"),
  .target(name: "CaptureBauhaus"),
  .target(name: "CaptureAudio"),
  .target(name: "CaptureSuggestions"),
]

/// Extension products embedded only by Tinycurve's distributable app target.
let journalEmbeddedProductDependencies: [TargetDependency] = [
  .target(name: "JournalWidget"),
  // iOS-only entry points used by Shortcuts, the Action Button, and the
  // system Share sheet. Native macOS keeps the shared app/framework path.
  .target(name: "JournalAppIntentsExtension", condition: .when([.ios])),
  .target(name: "JournalShareExtension", condition: .when([.ios])),
]

// MARK: - Info.plist

/// User-facing app name embedded in the archive and shown under the app icon.
/// Keep this aligned with the product name users should see on the Home Screen.
let journalBundleDisplayName: Plist.Value = "Tinycurve"

/// Short app bundle name used by `CFBundleName`.
/// Apple documents a 15-character limit for this value, and App Store Connect
/// validates it together with the display name during binary upload.
let journalBundleName: Plist.Value = "Tinycurve"

/// User-facing name for the WidgetKit extension bundle.
let journalWidgetBundleDisplayName: Plist.Value = "Tinycurve Widget"

/// Short bundle name for the WidgetKit extension.
let journalWidgetBundleName: Plist.Value = "TinycurveWidget"

/// User-facing name associated with Journal's background App Intents.
let journalAppIntentsBundleDisplayName: Plist.Value = "Tinycurve"

/// User-facing name shown by the system Share sheet.
let journalShareExtensionBundleDisplayName: Plist.Value = "Tinycurve"

/// Apple platforms that compile the shared SwiftUI Journal product.
///
/// The Mac destination is native macOS. Platform adapters keep AppKit and UIKit
/// at the UI boundary while JournalVault remains shared.
let journalDestinations: Destinations = [.iPhone, .iPad, .mac]

/// Minimum OS versions for Journal's native iOS and macOS products.
let journalDeploymentTargets: DeploymentTargets = .multiplatform(
  iOS: "26.1",
  macOS: "26.0"
)

/// Build setting expanded into both the signed CloudKit entitlement and each
/// host process's runtime storage-routing Info.plist key.
let journalCloudKitEnvironmentBuildSetting: Plist.Value = "$(CLOUDKIT_ENVIRONMENT)"

/// Runtime key used by `JournalVault` to scope local stores to the active
/// CloudKit server environment.
let journalCloudKitEnvironmentInfoPlistKey = "JournalCloudKitEnvironment"

/// Debug-variant configuration that connects supported signed destinations to
/// CloudKit Production while preserving debugger attachment and `DEBUG`
/// semantics.
let journalDebugProductionConfigurationName: ConfigurationName = "DebugProduction"

/// Configuration names shared by every Tinycurve target so dependencies always
/// build with matching debug or release semantics.
let journalConfigurations: [Configuration] = [
  .debug(name: "Debug"),
  .debug(name: journalDebugProductionConfigurationName),
  .release(name: "Release"),
]

/// App and extension configurations that additionally provide versioning,
/// CloudKit server selection, and APNs signing values.
///
/// CloudKit and APNs are independent environment axes. A developer-signed
/// `DebugProduction` reaches CloudKit Production while retaining the
/// development APNs entitlement required by its provisioning profile. Because
/// CloudKit only supports Development in Simulator, simulator builds override
/// the CloudKit value to keep runtime storage aligned with the server they
/// actually reach.
let journalBundleConfigurations: [Configuration] = [
  .debug(
    name: "Debug",
    settings: [
      "APS_ENVIRONMENT": "development",
      "CLOUDKIT_ENVIRONMENT": "Development",
      // The public-profile schema and UX are still under review. Do not add
      // this condition to DebugProduction or Release until their gates pass.
      "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) TINYCURVE_PROFILE",
    ],
    xcconfig: "xcconfig/Version.xcconfig"
  ),
  .debug(
    name: journalDebugProductionConfigurationName,
    settings: [
      "APS_ENVIRONMENT": "development",
      "CLOUDKIT_ENVIRONMENT": "Production",
      "CLOUDKIT_ENVIRONMENT[sdk=iphonesimulator*]": "Development",
    ],
    xcconfig: "xcconfig/Version.xcconfig"
  ),
  .release(
    name: "Release",
    settings: [
      "APS_ENVIRONMENT": "production",
      "CLOUDKIT_ENVIRONMENT": "Production",
      "CLOUDKIT_ENVIRONMENT[sdk=iphonesimulator*]": "Development",
    ],
    xcconfig: "xcconfig/Version.xcconfig"
  ),
]

/// Keeps `@testable import Tinycurve` and profile-specific tests on the same
/// compilation side of the development-only public-profile boundary.
let journalTinycurveTestConfigurations: [Configuration] = [
  .debug(
    name: "Debug",
    settings: [
      "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) TINYCURVE_PROFILE"
    ]
  ),
  .debug(name: journalDebugProductionConfigurationName),
  .release(name: "Release"),
]

let journalVersionInfoPlistKeys: [String: Plist.Value] = [
  "CFBundleShortVersionString": "$(MARKETING_VERSION)",
  "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
]

var journalInfoPlistKeys = journalVersionInfoPlistKeys.merging([
  "CFBundleDisplayName": journalBundleDisplayName,
  "CFBundleName": journalBundleName,
  "ITSAppUsesNonExemptEncryption": false,
  "LSApplicationCategoryType": "public.app-category.lifestyle",
  // Required for CloudKit share URLs to launch the app and deliver
  // CKShare.Metadata to the scene delegate.
  "CKSharingSupported": true,
  journalCloudKitEnvironmentInfoPlistKey: journalCloudKitEnvironmentBuildSetting,
  // CloudKit pushes remote changes to the device; the explicit vault sync
  // layer consumes these notifications for per-vault zones.
  "UIBackgroundModes": .array(["remote-notification"]),
  "UILaunchScreen": .dictionary([:]),
  // Capture components. Camera and microphone require direct permission; Photos
  // import uses the system picker and receives only the media the user selects.
  "NSCameraUsageDescription": "Take a photo to attach to a journal entry.",
  "NSPhotoLibraryUsageDescription":
    "Choose a photo, Live Photo, or video to attach to a journal entry.",
  "NSMicrophoneUsageDescription":
    "Record the ambient sound around you to attach to a journal entry.",
  // Optional authored-card location: when the Journal setting is enabled, new
  // cards record where they were written (LocationManager → Card.location).
  "NSLocationWhenInUseUsageDescription": "Attach where you are to a journal entry.",
]) { _, new in new }

if isTinycurveRevealEnabled {
  // Reveal's device server advertises this Bonjour service. Keeping it behind
  // the same generation flag prevents development metadata from shipping.
  journalInfoPlistKeys["NSBonjourServices"] = ["_reveal._tcp"]
}

let journalInfoPlist: InfoPlist = .extendingDefault(with: journalInfoPlistKeys)

// MARK: - Journal-local frameworks

/// A Journal-scoped static framework.
///
/// Tinycurve folds every app-local module into its final executable host. This
/// gives the app and each extension one link closure instead of loading sibling
/// dynamic images that can each absorb the same static package dependency.
/// Sources live under `Sources/<TargetName>` so the app directory stays compact
/// while keeping these modules app-scoped instead of `Shared/`.
func journalFramework(
  name: String,
  destinations: Destinations = journalDestinations,
  deploymentTargets: DeploymentTargets = journalDeploymentTargets,
  resources: ResourceFileElements? = nil,
  dependencies: [TargetDependency] = [],
  additionalSettings: SettingsDictionary = [:]
) -> Target {
  .target(
    name: name,
    destinations: destinations,
    product: .staticFramework,
    bundleId: "app.muukii.journal.\(name)",
    deploymentTargets: deploymentTargets,
    infoPlist: .default,
    resources: resources,
    buildableFolders: [BuildableFolder(stringLiteral: "Sources/\(name)")],
    dependencies: dependencies,
    settings: .settings(
      base: .frameworkTarget.merging(additionalSettings),
      configurations: journalConfigurations
    )
  )
}

// MARK: - Project

let project = Project(
  name: "Tinycurve",
  organizationName: AppConstants.organizationName,
  settings: .settings(
    base: .base.merging([
      // Tinycurve's local modules and package products are static archives.
      // Retain runtime-discovered Swift conformances and Preview registry
      // records that otherwise create no undefined symbol for the linker.
      "OTHER_LDFLAGS": "$(inherited) -all_load"
    ]),
    configurations: journalConfigurations
  ),
  targets: [
    .target(
      name: "Tinycurve",
      destinations: journalDestinations,
      product: .app,
      bundleId: "app.muukii.journal",
      deploymentTargets: journalDeploymentTargets,
      infoPlist: journalInfoPlist,
      resources: [
        "Resources/Journal/**"
      ],
      buildableFolders: ["Sources/Journal"],
      // iCloud + CloudKit for JournalVault's explicit vault sync. The container
      // id is the transport boundary used by `CloudKitDataStack`.
      // `com.apple.developer.icloud-container-environment` chooses the CloudKit
      // server database. Its value is independent from `aps-environment`, which
      // must match the signing profile's push environment. The Info.plist mirrors
      // the CloudKit value for runtime storage scoping, so development and
      // production keep separate local catalogs, vault stores, media files, and
      // CKSyncEngine state.
      // `com.apple.developer.journal.allow` lets `CaptureSuggestions` present the
      // system Journaling Suggestions picker (inert without it; device-only). Its
      // value is the string array `["suggestions"]`, NOT a boolean — it must match
      // exactly what the App ID's Journaling Suggestions capability writes into the
      // provisioning profile, or signing fails with an entitlement-mismatch error.
      // `com.apple.security.application-groups` is shared with `JournalWidget`
      // and the vault store layout. The app writes vault stores here; the widget
      // reads configured vault stores from the same App Group.
      // These Shared with You / Messages Collaboration entitlement keys are the
      // source contract for Tinycurve's saved-CKShare activity entry. The App
      // ID capabilities must be enabled and the provisioning profile regenerated
      // before a signed device build can exercise this feature; Project.swift
      // alone cannot grant the capability.
      entitlements: .dictionary([
        "com.apple.developer.icloud-container-identifiers": ["iCloud.app.muukii.journal"],
        "com.apple.developer.icloud-container-environment":
          journalCloudKitEnvironmentBuildSetting,
        "com.apple.developer.icloud-services": ["CloudKit"],
        "com.apple.developer.shared-with-you.collaboration": true,
        "com.apple.developer.shared-with-you": true,
        "com.apple.security.application-groups": ["group.app.muukii.journal"],
        "aps-environment": "$(APS_ENVIRONMENT)",
        "com.apple.developer.journal.allow": ["suggestions"],
      ]),
      dependencies: journalAppSourceDependencies
        + journalEmbeddedProductDependencies
        + journalDevelopmentDependencies,
      settings: .settings(
        base: .appTarget.merging([
          "ASSETCATALOG_COMPILER_APPICON_NAME": "Icon",
          // CloudKit and App Group entitlements cannot run under ad-hoc signing.
          "CODE_SIGN_IDENTITY[sdk=macosx*]": "Apple Development",
          "CODE_SIGN_ENTITLEMENTS[sdk=macosx*]": "Support/Tinycurve-macOS.entitlements",
          // Native Mac sandbox capabilities used by the same capture features
          // that request privacy permission through Info.plist on iOS.
          "ENABLE_RESOURCE_ACCESS_AUDIO_INPUT[sdk=macosx*]": "YES",
          "ENABLE_RESOURCE_ACCESS_CAMERA[sdk=macosx*]": "YES",
          "ENABLE_RESOURCE_ACCESS_LOCATION[sdk=macosx*]": "YES",
          "ENABLE_RESOURCE_ACCESS_PHOTO_LIBRARY[sdk=macosx*]": "YES",
        ]),
        configurations: journalBundleConfigurations
      )
    ),

    /// Development-only component catalog built through a normal iOS app
    /// executable instead of Xcode Preview's JIT runtime.
    ///
    /// The target compiles Tinycurve's app-owned UI sources directly and links
    /// every framework as a static archive. The project-wide `-all_load` policy
    /// retains otherwise unreferenced Preview registry records so StorybookKit
    /// can discover app-owned and framework-owned `#Preview` declarations.
    .target(
      name: "TinycurveStorybook",
      destinations: [.iPhone, .iPad],
      product: .app,
      bundleId: "app.muukii.journal.storybook",
      deploymentTargets: .iOS("26.1"),
      infoPlist: .extendingDefault(with: [
        "CFBundleDisplayName": "Tinycurve Storybook",
        "UILaunchScreen": .dictionary([:]),
      ]),
      resources: [
        "Resources/Journal/**"
      ],
      buildableFolders: [
        "Sources/Journal",
        "Sources/TinycurveStorybook",
      ],
      dependencies: journalAppSourceDependencies + [
        .external(name: "StorybookKit"),
        // The production app reaches this UI through its Share extension.
        // Link it directly here so its own Preview registry joins the catalog.
        .target(name: "JournalShareUI"),
      ],
      settings: .settings(
        base: .appTarget.merging([
          "ASSETCATALOG_COMPILER_APPICON_NAME": "Icon",
          "SWIFT_ACTIVE_COMPILATION_CONDITIONS":
            "$(inherited) TINYCURVE_STORYBOOK TINYCURVE_PROFILE",
        ]),
        configurations: journalConfigurations
      )
    ),

    // MARK: - Vault data layer (target architecture)

    // The vault persistence + sync foundation from `docs/VAULT_SYNC_DESIGN.md`:
    // a small catalog store plus per-vault SwiftData stores with CloudKit
    // mirroring *disabled*, and the explicit sync layer (`VaultSyncEngine`,
    // CKSyncEngine-backed) that owns CloudKit zones/records/assets. It is static
    // so every executable host links one complete local-module dependency graph.
    .target(
      name: "JournalVault",
      destinations: journalDestinations,
      product: .staticFramework,
      bundleId: "app.muukii.journal.JournalVault",
      deploymentTargets: journalDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Sources/JournalVault"],
      dependencies: [
        .sdk(name: "CloudKit", type: .framework),
        .external(name: "CloudKitData"),
        .external(name: "CloudKitDataStack"),
        .external(name: "TypedIdentifier"),
      ],
      settings: .settings(
        base: .frameworkTarget.merging([
          "APPLICATION_EXTENSION_API_ONLY": "YES"
        ]),
        configurations: journalConfigurations
      )
    ),

    .target(
      name: "JournalVaultTests",
      destinations: journalDestinations,
      product: .unitTests,
      bundleId: "app.muukii.journal.JournalVaultTests",
      deploymentTargets: journalDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Tests/JournalVaultTests"],
      dependencies: [
        .external(name: "CloudKitData"),
        .external(name: "CloudKitDataStack"),
        .external(name: "TypedIdentifier"),
        .target(name: "JournalVault"),
      ],
      settings: .settings(
        base: [:],
        configurations: journalConfigurations
      )
    ),

    .target(
      name: "TinycurveTests",
      destinations: journalDestinations,
      product: .unitTests,
      bundleId: "app.muukii.journal.TinycurveTests",
      deploymentTargets: journalDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Tests/TinycurveTests"],
      dependencies: [
        .external(name: "TypedIdentifier"),
        // TinycurveTests imports these app-local modules directly. Declare the
        // compile and link edges instead of relying on the app target to expose
        // them transitively.
        .target(name: "AppUIComponents"),
        .target(name: "CaptureAudio"),
        .target(name: "CaptureBauhaus"),
        .target(name: "CaptureDoodle"),
        .target(name: "CapturePhoto"),
        .target(name: "JournalShareUI"),
        .target(name: "JournalVault"),
        .target(name: "Tinycurve"),
      ],
      settings: .settings(
        base: [:],
        configurations: journalTinycurveTestConfigurations
      )
    ),

    // MARK: - System capture foundations

    // Extension-safe App Intents entities, Quick Capture preferences, app
    // navigation requests, and the single local-post transaction boundary used
    // by both Shortcuts and the Share extension.
    .target(
      name: "JournalIntents",
      destinations: journalDestinations,
      product: .staticFramework,
      bundleId: "app.muukii.journal.JournalIntents",
      deploymentTargets: journalDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Sources/JournalIntents"],
      dependencies: [
        .sdk(name: "AppIntents", type: .framework),
        .sdk(name: "WidgetKit", type: .framework),
        .target(name: "JournalVault"),
      ],
      settings: .settings(
        base: .frameworkTarget.merging([
          "APPLICATION_EXTENSION_API_ONLY": "YES"
        ]),
        configurations: journalConfigurations
      )
    ),

    // Runs text-only posts without launching the containing app. It commits to
    // the App Group vault and durable outbox; CloudKit transport stays app-owned.
    .target(
      name: "JournalAppIntentsExtension",
      destinations: [.iPhone, .iPad],
      product: .extensionKitExtension,
      bundleId: "app.muukii.journal.AppIntentsExtension",
      deploymentTargets: .iOS("26.1"),
      infoPlist: .extendingDefault(
        with: journalVersionInfoPlistKeys.merging([
          "CFBundleDisplayName": journalAppIntentsBundleDisplayName,
          "CFBundleExecutable": "$(EXECUTABLE_NAME)",
          "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)",
          "CFBundleName": "TinycurveAct",
          journalCloudKitEnvironmentInfoPlistKey: journalCloudKitEnvironmentBuildSetting,
          "EXAppExtensionAttributes": .dictionary([
            "EXExtensionPointIdentifier": "com.apple.appintents-extension"
          ]),
        ]) { _, new in new }),
      buildableFolders: ["Sources/JournalAppIntentsExtension"],
      entitlements: .dictionary([
        "com.apple.security.application-groups": ["group.app.muukii.journal"]
      ]),
      dependencies: [
        .sdk(name: "AppIntents", type: .framework),
        .sdk(name: "ExtensionFoundation", type: .framework),
        .target(name: "JournalIntents"),
        .target(name: "JournalVault"),
      ],
      settings: .settings(
        base: .base.merging([
          "APPLICATION_EXTENSION_API_ONLY": "YES"
        ]),
        configurations: journalBundleConfigurations
      )
    ),

    // Custom SwiftUI Share sheet for text, links, media, and files. Like the
    // App Intents extension, it receives only App Group access and never starts
    // CloudKit transport in its short-lived process.
    .target(
      name: "JournalShareExtension",
      destinations: [.iPhone, .iPad],
      product: .appExtension,
      bundleId: "app.muukii.journal.ShareExtension",
      deploymentTargets: .iOS("26.1"),
      infoPlist: .extendingDefault(
        with: journalVersionInfoPlistKeys.merging([
          "CFBundleDisplayName": journalShareExtensionBundleDisplayName,
          "CFBundleExecutable": "$(EXECUTABLE_NAME)",
          "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)",
          "CFBundleName": "TinycurveShare",
          journalCloudKitEnvironmentInfoPlistKey: journalCloudKitEnvironmentBuildSetting,
          "NSExtension": .dictionary([
            "NSExtensionAttributes": .dictionary([
              "NSExtensionActivationRule": .dictionary([
                "NSExtensionActivationDictionaryVersion": 2,
                "NSExtensionActivationUsesStrictMatching": true,
                "NSExtensionActivationSupportsText": true,
                "NSExtensionActivationSupportsWebURLWithMaxCount": 1,
                "NSExtensionActivationSupportsImageWithMaxCount": 10,
                "NSExtensionActivationSupportsMovieWithMaxCount": 10,
                "NSExtensionActivationSupportsFileWithMaxCount": 10,
              ])
            ]),
            "NSExtensionPointIdentifier": "com.apple.share-services",
            "NSExtensionPrincipalClass": "$(PRODUCT_MODULE_NAME).ShareViewController",
          ]),
        ]) { _, new in new }),
      buildableFolders: ["Sources/JournalShareExtension"],
      entitlements: .dictionary([
        "com.apple.security.application-groups": ["group.app.muukii.journal"]
      ]),
      dependencies: [
        .target(name: "JournalShareUI")
      ],
      settings: .settings(
        base: .base.merging([
          "APPLICATION_EXTENSION_API_ONLY": "YES"
        ]),
        configurations: journalBundleConfigurations
      )
    ),

    // Review UI and import pipeline for the Share extension. This lives outside
    // the `.appex` because Xcode Previews does not support share-service
    // extension targets, and because a framework can carry a unit-test target.
    // `JournalShareExtension` keeps only its principal `ShareViewController`.
    //
    // This remains a separate static module so its UI can be tested without
    // making the share-service extension target itself the source owner.
    // TinycurveStorybook force-loads this archive and discovers the Preview
    // registry through its normal executable runtime.
    journalFramework(
      name: "JournalShareUI",
      dependencies: [
        .sdk(name: "AVFoundation", type: .framework),
        .sdk(name: "UniformTypeIdentifiers", type: .framework),
        .target(name: "JournalIntents"),
        .target(name: "JournalVault"),
      ],
      additionalSettings: [
        "APPLICATION_EXTENSION_API_ONLY": "YES"
      ]
    ),

    .target(
      name: "JournalIntentsTests",
      destinations: journalDestinations,
      product: .unitTests,
      bundleId: "app.muukii.journal.JournalIntentsTests",
      deploymentTargets: journalDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Tests/JournalIntentsTests"],
      dependencies: [
        .target(name: "JournalIntents"),
        .target(name: "JournalVault"),
      ],
      settings: .settings(
        base: [:],
        configurations: journalConfigurations
      )
    ),

    // MARK: - Widget extension

    // Reads the vault catalog and the configured vault content store from the
    // App Group via `JournalVault`. It carries the same App Group and iCloud
    // entitlements as the app. CloudKit server and APNs environment values are
    // expanded independently per configuration, just like the app's.
    .target(
      name: "JournalWidget",
      destinations: journalDestinations,
      product: .appExtension,
      bundleId: "app.muukii.journal.JournalWidget",
      deploymentTargets: journalDeploymentTargets,
      infoPlist: .dictionary([
        "CFBundleDisplayName": journalWidgetBundleDisplayName,
        "CFBundleExecutable": "$(EXECUTABLE_NAME)",
        "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)",
        "CFBundleName": journalWidgetBundleName,
        "CFBundleShortVersionString": "$(MARKETING_VERSION)",
        "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
        journalCloudKitEnvironmentInfoPlistKey: journalCloudKitEnvironmentBuildSetting,
        "NSExtension": .dictionary([
          "NSExtensionPointIdentifier": "com.apple.widgetkit-extension"
        ]),
      ]),
      resources: [
        "Resources/JournalWidget/**"
      ],
      buildableFolders: ["Sources/JournalWidget"],
      entitlements: .dictionary([
        "com.apple.developer.icloud-container-identifiers": ["iCloud.app.muukii.journal"],
        "com.apple.developer.icloud-container-environment":
          journalCloudKitEnvironmentBuildSetting,
        "com.apple.developer.icloud-services": ["CloudKit"],
        "com.apple.security.application-groups": ["group.app.muukii.journal"],
        "aps-environment": "$(APS_ENVIRONMENT)",
      ]),
      dependencies: [
        .target(name: "CaptureBauhaus"),
        .target(name: "CaptureDoodle"),
        .target(name: "JournalIntents"),
        .target(name: "JournalVault"),
      ],
      settings: .settings(
        base: .base.merging([
          "APPLICATION_EXTENSION_API_ONLY": "YES",
          "CODE_SIGN_IDENTITY[sdk=macosx*]": "Apple Development",
          "CODE_SIGN_ENTITLEMENTS[sdk=macosx*]": "Support/JournalWidget-macOS.entitlements",
          "ENABLE_APP_SANDBOX[sdk=macosx*]": "YES",
          "ENABLE_HARDENED_RUNTIME[sdk=macosx*]": "YES",
          "ENABLE_OUTGOING_NETWORK_CONNECTIONS[sdk=macosx*]": "YES",
        ]),
        configurations: journalBundleConfigurations
      )
    ),

    journalFramework(
      name: "MuColor",
      resources: [
        "Resources/MuColor/Assets.xcassets"
      ]
    ),
    journalFramework(
      name: "AppUIComponents",
      resources: ["Resources/AppUIComponents/**"],
      dependencies: [
        .sdk(name: "AVFoundation", type: .framework),
        .sdk(name: "CloudKit", type: .framework),
        .sdk(name: "LinkPresentation", type: .framework),
        .sdk(name: "MapKit", type: .framework),
        .sdk(name: "SharedWithYou", type: .framework),
        .sdk(name: "SwiftData", type: .framework),
        .external(name: "SwiftUIIntrospect"),
        .external(name: "TypedIdentifier"),
        .target(name: "CaptureBauhaus"),
        .target(name: "CaptureDoodle"),
        .target(name: "JournalVault"),
        .target(name: "MuColor"),
        .external(name: "GaussianLinearGradient"),
        .external(
          name: "SwiftUISnapDraggingModifier",
          condition: .when([.ios])
        ),
      ]
    ),
    .target(
      name: "AppUIComponentsTests",
      destinations: journalDestinations,
      product: .unitTests,
      bundleId: "app.muukii.journal.AppUIComponentsTests",
      deploymentTargets: journalDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Tests/AppUIComponentsTests"],
      dependencies: [
        .target(name: "AppUIComponents")
      ],
      settings: .settings(
        base: [:],
        configurations: journalConfigurations
      )
    ),
    journalFramework(name: "MuHaptics"),
    journalFramework(
      name: "CapturePhoto",
      dependencies: [
        .sdk(name: "AVFoundation", type: .framework),
        .sdk(name: "ImageIO", type: .framework),
        .sdk(name: "UniformTypeIdentifiers", type: .framework),
      ]
    ),
    .target(
      name: "CapturePhotoTests",
      destinations: journalDestinations,
      product: .unitTests,
      bundleId: "app.muukii.journal.CapturePhotoTests",
      deploymentTargets: journalDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Tests/CapturePhotoTests"],
      dependencies: [
        .target(name: "CapturePhoto")
      ],
      settings: .settings(
        base: [:],
        configurations: journalConfigurations
      )
    ),
    // App-owned iPhone/iPad profile-image crop façade. Native macOS exposes no
    // profile editing path and therefore does not compile this target.
    journalFramework(
      name: "ImageCropper",
      destinations: [.iPhone, .iPad],
      deploymentTargets: .iOS("26.1"),
      resources: ["Resources/ImageCropper/**"],
      dependencies: [
        .external(name: "BrightroomEngine"),
        .external(name: "BrightroomParametric"),
        .external(name: "BrightroomUI"),
        .sdk(name: "ImageIO", type: .framework),
        .sdk(name: "UniformTypeIdentifiers", type: .framework),
      ]
    ),
    .target(
      name: "ImageCropperTests",
      destinations: [.iPhone, .iPad],
      product: .unitTests,
      bundleId: "app.muukii.journal.ImageCropperTests",
      deploymentTargets: .iOS("26.1"),
      infoPlist: .default,
      buildableFolders: ["Tests/ImageCropperTests"],
      dependencies: [
        .target(name: "ImageCropper")
      ],
      settings: .settings(
        base: [:],
        configurations: journalConfigurations
      )
    ),
    // Pure SwiftUI vector canvas (Canvas/Path) with drawing-time haptics.
    journalFramework(
      name: "CaptureDoodle",
      dependencies: [
        .sdk(name: "CoreHaptics", type: .framework)
      ]
    ),
    // Pure SwiftUI grid composer for Bauhaus-style geometric journal artwork.
    journalFramework(name: "CaptureBauhaus"),
    journalFramework(
      name: "CaptureAudio",
      dependencies: [
        .sdk(name: "AVFoundation", type: .framework)
      ]
    ),
    .target(
      name: "CaptureAudioTests",
      destinations: journalDestinations,
      product: .unitTests,
      bundleId: "app.muukii.journal.CaptureAudioTests",
      deploymentTargets: journalDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Tests/CaptureAudioTests"],
      dependencies: [
        .target(name: "CaptureAudio")
      ],
      settings: .settings(
        base: [:],
        configurations: journalConfigurations
      )
    ),
    // `JournalingSuggestions` (and `HealthKit`, used to read workout quantities)
    // ship only in the device SDK — they are absent from the Simulator SDK, so an
    // explicit `.sdk` link would break Simulator builds. The framework instead
    // `import`s them behind `#if canImport(...)` and relies on Swift autolinking,
    // keeping the target buildable for both device and Simulator.
    journalFramework(name: "CaptureSuggestions"),

    // MARK: - UI Tests (temporary, for Settings UI verification)
    .target(
      name: "TinycurveUITests",
      destinations: journalDestinations,
      product: .uiTests,
      bundleId: "app.muukii.journal.UITests",
      deploymentTargets: journalDeploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Tests/JournalUITests"],
      dependencies: [
        .target(name: "Tinycurve")
      ],
      settings: .settings(
        base: [:],
        configurations: journalConfigurations
      )
    ),
  ],
  schemes: [
    .scheme(
      name: "JournalVaultTests",
      buildAction: .buildAction(targets: ["JournalVaultTests"]),
      testAction: .targets([
        .testableTarget(
          target: "JournalVaultTests",
          parallelization: .swiftTestingOnly
        )
      ])
    ),
    .scheme(
      name: "Tinycurve Production",
      shared: true,
      buildAction: .buildAction(targets: ["Tinycurve"]),
      runAction: .runAction(
        configuration: journalDebugProductionConfigurationName,
        attachDebugger: true,
        executable: .executable(.target("Tinycurve"))
      )
    ),
    .scheme(
      name: "TinycurveStorybook",
      shared: true,
      buildAction: .buildAction(targets: ["TinycurveStorybook"]),
      runAction: .runAction(
        configuration: "Debug",
        attachDebugger: true,
        executable: .executable(.target("TinycurveStorybook"))
      )
    ),
    .scheme(
      name: "TinycurveTests",
      buildAction: .buildAction(targets: ["TinycurveTests"]),
      testAction: .targets([
        .testableTarget(
          target: "TinycurveTests",
          parallelization: .swiftTestingOnly
        )
      ])
    ),
    .scheme(
      name: "AppUIComponentsTests",
      buildAction: .buildAction(targets: ["AppUIComponentsTests"]),
      testAction: .targets([
        .testableTarget(
          target: "AppUIComponentsTests",
          parallelization: .swiftTestingOnly
        )
      ])
    ),
    .scheme(
      name: "JournalIntentsTests",
      buildAction: .buildAction(targets: ["JournalIntentsTests"]),
      testAction: .targets([
        .testableTarget(
          target: "JournalIntentsTests",
          parallelization: .swiftTestingOnly
        )
      ])
    ),
    .scheme(
      name: "CapturePhotoTests",
      buildAction: .buildAction(targets: ["CapturePhotoTests"]),
      testAction: .targets([
        .testableTarget(
          target: "CapturePhotoTests",
          parallelization: .swiftTestingOnly
        )
      ])
    ),
    .scheme(
      name: "CaptureAudioTests",
      buildAction: .buildAction(targets: ["CaptureAudioTests"]),
      testAction: .targets([
        .testableTarget(
          target: "CaptureAudioTests",
          parallelization: .swiftTestingOnly
        )
      ])
    ),
    .scheme(
      name: "ImageCropperTests",
      buildAction: .buildAction(targets: ["ImageCropperTests"]),
      testAction: .targets([
        .testableTarget(
          target: "ImageCropperTests",
          parallelization: .swiftTestingOnly
        )
      ])
    ),
  ]
)
