import JournalVault
import MuColor
import SwiftUI

#if DEBUG
  import MuHaptics
#endif

/// App-wide `UserDefaults` keys for Journal.
enum JournalDefaults {
  private static let cloudKitEnvironmentKeySuffix = VaultCloudKitEnvironment.current.rawValue

  private static func cloudKitScopedKey(_ baseKey: String) -> String {
    "\(baseKey).\(cloudKitEnvironmentKeySuffix)"
  }

  /// Selected key accent color id.
  ///
  /// The storage key intentionally retains its legacy spelling so existing
  /// theme choices can be mapped to the new accent-only model.
  static let accentColorID = "journal.theme.id"

  /// Selected appearance preference id. Resolved against
  /// `JournalAppearancePreference` before applying the scene color scheme.
  static let appearancePreferenceID = "journal.appearancePreference.id"

  /// Whether newly authored cards should automatically attach the current
  /// coordinate when system location permission allows it.
  static let shouldAttachLocationToNewCards = "journal.creation.attachLocation"

  /// Last settings pane selected in the macOS sidebar.
  ///
  /// This is a presentation preference for the independent Settings scene. It
  /// is intentionally local to the Mac and does not belong in vault data.
  static let macOSSettingsPaneID = "journal.macos.settings.pane.id"

  /// Whether first-run onboarding has been completed.
  ///
  /// `RootView` uses this only after launch-time vault recovery has determined
  /// that no local or remote vaults exist. Existing vault state routes directly
  /// to the main vault flow, even after reinstall.
  static let hasCompletedOnboarding = "journal.onboarding.completed"

  /// Last vault the user successfully opened from the vault picker.
  ///
  /// Stored as a `VaultID.uuidString` because this is a per-device presentation
  /// preference, not catalog data that should sync through `JournalVault`.
  /// Scoped by CloudKit environment because development and production catalogs
  /// live in separate local stores.
  static var lastSelectedVaultID: String {
    cloudKitScopedKey("journal.vault.lastSelected.id")
  }

  /// Whether the app has resolved its first vault availability decision.
  ///
  /// `RootView` uses this as a presentation cache only. The vault runtime still
  /// starts on every launch, but only the first install launch blocks while the
  /// app decides whether to recover iCloud vaults or continue from local-only state.
  /// Scoped by CloudKit environment so a Development recovery decision cannot
  /// skip the Production discovery pass.
  static var hasResolvedInitialVaultAvailability: String {
    cloudKitScopedKey("journal.vault.initialAvailability.resolved")
  }
}

/// The user's app-wide appearance preference.
///
/// `.system` follows the device setting. `.light` and `.dark` request a concrete
/// SwiftUI `ColorScheme` for the whole Journal scene, including the active
/// `MuColor` palette resolution.
enum JournalAppearancePreference: String, CaseIterable, Identifiable, Sendable {
  case system
  case light
  case dark

  var id: String { rawValue }

  /// User-facing label for Settings.
  var title: LocalizedStringResource {
    switch self {
    case .system: "System"
    case .light: "Light"
    case .dark: "Dark"
    }
  }

  /// The color scheme requested from SwiftUI, or `nil` to follow the device.
  var colorScheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }

  /// Resolves a persisted raw value, falling back to `.system` for unknown ids.
  static func with(id: String) -> Self {
    Self(rawValue: id) ?? .system
  }
}

struct SettingsScreen: View {

  var body: some View {
    #if os(macOS)
      MacSettingsScreen()
    #else
      NavigationStack {
        SettingsView()
      }
    #endif
  }
}

struct SettingsView: View {

  @Environment(JournalVaultRuntime.self) private var vaultRuntime

  @AppStorage(JournalDefaults.accentColorID)
  private var accentColorID: String = AccentColor.default.id
  @AppStorage(JournalDefaults.appearancePreferenceID)
  private var appearancePreferenceID: String = JournalAppearancePreference.system.rawValue
  @AppStorage(JournalDefaults.shouldAttachLocationToNewCards)
  private var shouldAttachLocationToNewCards: Bool = true

  /// Drives the manual re-showing of onboarding from this screen. Unlike the
  /// first-run path, this presents over the app and dismisses on completion —
  /// it never touches `hasCompletedOnboarding`.
  @State private var isShowingOnboarding = false

  var body: some View {
    Form {
      #if TINYCURVE_PROFILE && os(iOS)
        if JournalFeatureFlags.isProfileEnabled {
          ProfileSettingsSection()
        }
      #endif

      #if DEBUG
        Section {
          NavigationLink {
            VaultRuntimeDebugView(runtime: vaultRuntime)
          } label: {
            VaultRuntimeSummaryRow(runtime: vaultRuntime)
          }
        } header: {
          Text("Vault Runtime")
        } footer: {
          Text("Debug surface for the selected vault instance and explicit sync runtime.")
        }
        .settingsListRowBackground()
      #endif

      NavigationLink {
        AccentColorSelectionView()
      } label: {
        HStack {
          Label("Accent Color", systemImage: "paintpalette")

          Spacer(minLength: 0)

          Text(AccentColor.with(id: accentColorID).name)
            .foregroundStyle(.secondary)
        }
      }
      .settingsListRowBackground()

      AppearanceSection(selectionID: $appearancePreferenceID)
      LocationSection(isEnabled: $shouldAttachLocationToNewCards)
      SystemNotificationSettingsSection()
      CloudStorageEstimateSection(runtime: vaultRuntime)
      WidgetInstructionsSection()

      #if DEBUG
        Section("Lab") {
          NavigationLink {
            HapticEditorView()
          } label: {
            Label("Haptics", systemImage: "iphone.radiowaves.left.and.right")
          }

          NavigationLink {
            HapticTapSequencerView()
          } label: {
            Label("Haptic Doodle", systemImage: "hand.tap")
          }
        }
        .settingsListRowBackground()
      #endif

      Section("About") {
        NavigationLink {
          JournalHelpView()
        } label: {
          Label("Help", systemImage: "questionmark.circle")
        }

        NavigationLink {
          PrivacyPolicyView()
        } label: {
          Label("Privacy Policy", systemImage: "hand.raised")
        }

        Button {
          isShowingOnboarding = true
        } label: {
          Label("Show Onboarding", systemImage: "sparkles")
        }
      }
      .settingsListRowBackground()
    }
    .scrollContentBackground(.hidden)
    .background(.background)
    .navigationTitle("Settings")
    .appInlineNavigationTitle()
    .sensoryFeedback(.selection, trigger: appearancePreferenceID)
    .sensoryFeedback(.selection, trigger: shouldAttachLocationToNewCards)
    .appFullScreenCover(isPresented: $isShowingOnboarding) {
      OnboardingView(onComplete: { isShowingOnboarding = false })
    }
  }
}

#if os(macOS)
  /// Stable destinations presented as peer tabs in the macOS Settings sidebar.
  ///
  /// The persisted raw value restores navigation state without coupling the
  /// view hierarchy to an index whose meaning could change as panes evolve.
  private enum MacSettingsPane: String, Hashable {
    case general
    case appearance
    case storage
    case widgets
    case about
    #if DEBUG
      case developer
    #endif
  }

  /// Native macOS Settings shell that adapts peer tabs into a sidebar.
  private struct MacSettingsScreen: View {

    @AppStorage(JournalDefaults.macOSSettingsPaneID)
    private var selectedPane = MacSettingsPane.general

    var body: some View {
      TabView(selection: $selectedPane) {
        Tab("General", systemImage: "gearshape", value: .general) {
          NavigationStack {
            MacGeneralSettingsPane()
          }
        }

        Tab("Appearance", systemImage: "circle.lefthalf.filled", value: .appearance) {
          NavigationStack {
            MacAppearanceSettingsPane()
          }
        }

        Tab("Storage", systemImage: "externaldrive", value: .storage) {
          NavigationStack {
            MacStorageSettingsPane()
          }
        }

        Tab("Widgets", systemImage: "square.grid.2x2", value: .widgets) {
          NavigationStack {
            WidgetInstructionsView()
          }
        }

        Tab("About", systemImage: "info.circle", value: .about) {
          NavigationStack {
            MacAboutSettingsPane()
          }
        }

        #if DEBUG
          Tab("Developer", systemImage: "hammer", value: .developer) {
            NavigationStack {
              MacDeveloperSettingsPane()
            }
          }
        #endif
      }
      .tabViewStyle(.sidebarAdaptable)
    }
  }

  /// General preferences that affect authored entries and system integration.
  private struct MacGeneralSettingsPane: View {

    @AppStorage(JournalDefaults.shouldAttachLocationToNewCards)
    private var shouldAttachLocationToNewCards = true

    var body: some View {
      Form {
        MacSettingsPaneHeader(
          title: "General",
          description: "Manage preferences for new entries and system integrations.",
          systemImage: "gearshape"
        )

        LocationSection(isEnabled: $shouldAttachLocationToNewCards)
        SystemNotificationSettingsSection()
      }
      .macSettingsFormStyle()
      .navigationTitle("General")
      .sensoryFeedback(.selection, trigger: shouldAttachLocationToNewCards)
    }
  }

  /// Visual preferences shared by Tinycurve's app windows.
  private struct MacAppearanceSettingsPane: View {

    @AppStorage(JournalDefaults.accentColorID)
    private var accentColorID = AccentColor.default.id
    @AppStorage(JournalDefaults.appearancePreferenceID)
    private var appearancePreferenceID = JournalAppearancePreference.system.rawValue

    var body: some View {
      Form {
        MacSettingsPaneHeader(
          title: "Appearance",
          description: "Choose how Tinycurve looks across every window.",
          systemImage: "circle.lefthalf.filled"
        )

        Section("Accent Color") {
          NavigationLink {
            AccentColorSelectionView()
          } label: {
            HStack {
              Label("Accent Color", systemImage: "paintpalette")

              Spacer(minLength: 0)

              Text(AccentColor.with(id: accentColorID).name)
                .foregroundStyle(.secondary)
            }
          }
        }

        Section {
          Picker("Appearance", selection: $appearancePreferenceID) {
            ForEach(JournalAppearancePreference.allCases) { preference in
              Text(preference.title)
                .tag(preference.rawValue)
            }
          }
          .labelsHidden()
          .pickerStyle(.segmented)
        } header: {
          Text("Appearance")
        } footer: {
          Text("System follows the Mac setting. Light and Dark override it for Tinycurve.")
        }
      }
      .macSettingsFormStyle()
      .navigationTitle("Appearance")
      .sensoryFeedback(.selection, trigger: appearancePreferenceID)
    }
  }

  /// CloudKit payload estimates for the app and each vault.
  private struct MacStorageSettingsPane: View {

    @Environment(JournalVaultRuntime.self) private var vaultRuntime

    var body: some View {
      CloudStorageEstimateView(
        runtime: vaultRuntime,
        presentsAsSettingsPane: true
      )
    }
  }

  /// Support, legal information, and the reusable onboarding entry point.
  private struct MacAboutSettingsPane: View {

    @State private var isShowingOnboarding = false

    var body: some View {
      Form {
        MacSettingsPaneHeader(
          title: "About",
          description: "Find help, review privacy information, or replay the introduction.",
          systemImage: "info.circle"
        )

        Section("Support") {
          NavigationLink {
            JournalHelpView()
          } label: {
            Label("Help", systemImage: "questionmark.circle")
          }
        }

        Section("Privacy") {
          NavigationLink {
            PrivacyPolicyView()
          } label: {
            Label("Privacy Policy", systemImage: "hand.raised")
          }
        }

        Section("Introduction") {
          Button {
            isShowingOnboarding = true
          } label: {
            Label("Show Onboarding", systemImage: "sparkles")
          }
        }
      }
      .macSettingsFormStyle()
      .navigationTitle("About")
      .appFullScreenCover(isPresented: $isShowingOnboarding) {
        OnboardingView(onComplete: { isShowingOnboarding = false })
      }
    }
  }

  #if DEBUG
    /// Debug-only runtime inspection and experimental haptic tools.
    private struct MacDeveloperSettingsPane: View {

      @Environment(JournalVaultRuntime.self) private var vaultRuntime

      var body: some View {
        Form {
          MacSettingsPaneHeader(
            title: "Developer",
            description: "Inspect the active vault runtime and experimental tools.",
            systemImage: "hammer"
          )

          Section {
            NavigationLink {
              VaultRuntimeDebugView(runtime: vaultRuntime)
            } label: {
              VaultRuntimeSummaryRow(runtime: vaultRuntime)
            }
          } header: {
            Text("Vault Runtime")
          } footer: {
            Text("Debug surface for the selected vault instance and explicit sync runtime.")
          }

          Section("Lab") {
            NavigationLink {
              HapticEditorView()
            } label: {
              Label("Haptics", systemImage: "iphone.radiowaves.left.and.right")
            }

            NavigationLink {
              HapticTapSequencerView()
            } label: {
              Label("Haptic Doodle", systemImage: "hand.tap")
            }
          }
        }
        .macSettingsFormStyle()
        .navigationTitle("Developer")
      }
    }
  #endif

  /// Centered identity card at the top of a macOS Settings pane.
  private struct MacSettingsPaneHeader: View {

    let title: LocalizedStringResource
    let description: LocalizedStringResource
    let systemImage: String

    var body: some View {
      VStack(spacing: 12) {
        Image(systemName: systemImage)
          .font(.system(size: 34, weight: .semibold))
          .foregroundStyle(.tint)
          .frame(width: 64, height: 64)
          .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
              .fill(.tint.opacity(0.12))
          )

        Text(title)
          .font(.largeTitle.bold())

        Text(description)
          .font(.body)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity)
      .padding(.horizontal, 24)
      .padding(.vertical, 26)
      .accessibilityElement(children: .combine)
    }
  }

  extension View {

    /// Applies the shared native grouped presentation used by macOS panes.
    fileprivate func macSettingsFormStyle() -> some View {
      formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(.background)
    }
  }
#endif

// MARK: - Fileprivate Views

/// A form section for choosing whether Journal follows the device appearance or
/// requests a fixed Light/Dark scheme.
private struct AppearanceSection: View {

  @Binding var selectionID: String

  var body: some View {
    Section {
      Picker("Appearance", selection: $selectionID) {
        ForEach(JournalAppearancePreference.allCases) { preference in
          Text(preference.title)
            .tag(preference.rawValue)
        }
      }
      .pickerStyle(.segmented)
    } header: {
      Text("Appearance")
    } footer: {
      Text("System follows the device setting. Light and Dark override it for Journal.")
    }
    .settingsListRowBackground()
  }
}

#if TINYCURVE_PROFILE && os(iOS)
  /// The iPhone and iPad Settings entry point for the app-global public profile.
  ///
  /// Native macOS intentionally exposes no Profile destination and therefore
  /// never resolves or mutates the public CloudKit user profile.
  private struct ProfileSettingsSection: View {

    @Environment(JournalUserProfile.self) private var profile

    var body: some View {
      Section {
        NavigationLink {
          ProfileSettingsView()
        } label: {
          HStack(spacing: 12) {
            Label("Profile", systemImage: "person.crop.circle")

            Spacer(minLength: 0)

            if profile.loadState == .loading {
              ProgressView()
                .controlSize(.small)
            } else {
              if let nickname = profile.nickname {
                Text(nickname)
                  .foregroundStyle(.secondary)
                  .lineLimit(1)
              }

              if profile.imageData != nil {
                ProfileImageAvatar(imageData: profile.imageData, diameter: 28)
              }
            }
          }
        }
      } header: {
        Text("Profile")
      } footer: {
        Text("Set the nickname and photo that identify you in collaborative Tinycurve features.")
      }
      .settingsListRowBackground()
      .task {
        await profile.loadIfNeeded()
      }
    }
  }
#endif

/// A form section that links to the OS-level widget installation guide.
private struct WidgetInstructionsSection: View {

  var body: some View {
    Section {
      NavigationLink {
        WidgetInstructionsView()
      } label: {
        Label("Add Widgets", systemImage: "square.grid.2x2")
      }
    } header: {
      Text("Widgets")
    } footer: {
      Text("Instructions for adding Tinycurve to the Home Screen, Lock Screen, and StandBy.")
    }
    .settingsListRowBackground()
  }
}

/// A form section for the app-wide location attachment preference.
private struct LocationSection: View {

  @Binding var isEnabled: Bool

  var body: some View {
    Section {
      Toggle(isOn: $isEnabled) {
        Label("Attach Location", systemImage: "location")
      }
    } header: {
      Text("Location")
    } footer: {
      Text(
        "When enabled, new entries attach your current location automatically when Tinycurve has permission."
      )
    }
    .settingsListRowBackground()
  }
}

/// Settings surface for the app-scoped system notification authorization.
///
/// This section never creates a local notification. It only exposes the live
/// UserNotifications state and offers the operating system's permission or
/// settings route when that is the appropriate next action.
private struct SystemNotificationSettingsSection: View {

  @Environment(SystemNotificationAuthorization.self) private var authorization

  var body: some View {
    Section {
      switch authorization.status {
      case .unresolved:
        LabeledContent("Status") {
          HStack(spacing: 8) {
            ProgressView()
              .controlSize(.small)
            Text("Checking")
              .foregroundStyle(.secondary)
          }
        }

      case .notDetermined:
        Button {
          Task { await authorization.requestAuthorization() }
        } label: {
          Label("Enable Notifications", systemImage: "bell.badge")
        }

      case .denied:
        LabeledContent("Status", value: "Off")
        Button(action: authorization.openSystemNotificationSettings) {
          Label(settingsActionTitle, systemImage: "gearshape")
        }

      case .enabled(let delivery):
        LabeledContent("Status") {
          Text(delivery.settingsStatusTitle)
        }

        if delivery.isAlertEnabled == false {
          LabeledContent("Alerts", value: "Off")
        }

        if delivery.isSoundEnabled == false {
          LabeledContent("Sound", value: "Off")
        }

        Button(action: authorization.openSystemNotificationSettings) {
          Label(settingsActionTitle, systemImage: "gearshape")
        }
      }
    } header: {
      Text("Notifications")
    } footer: {
      switch authorization.status {
      case .unresolved:
        EmptyView()
      case .notDetermined:
        Text("Enable alerts and sounds for updates in shared Vaults.")
      case .denied:
        Text(settingsGuidance)
      case .enabled:
        Text("Tinycurve uses notifications only for updates in shared Vaults.")
      }
    }
    .settingsListRowBackground()
    .task {
      await authorization.refresh()
    }
  }

  private var settingsActionTitle: LocalizedStringResource {
    #if os(iOS)
      "Open Notification Settings"
    #else
      "Open System Settings"
    #endif
  }

  private var settingsGuidance: LocalizedStringResource {
    #if os(iOS)
      "Turn on Allow Notifications in Settings to receive shared Vault updates."
    #else
      "Open System Settings, then choose Notifications > Tinycurve to turn on shared Vault notifications."
    #endif
  }
}

extension SystemNotificationAuthorization.Status.Delivery {

  /// Short status text for the Settings row without exposing authorization
  /// mechanics as a product concept.
  fileprivate var settingsStatusTitle: LocalizedStringResource {
    switch self {
    case .immediate:
      "On"
    case .quiet:
      "Quiet"
    }
  }
}

/// A form section that opens Journal's local CloudKit storage estimate.
private struct CloudStorageEstimateSection: View {

  let runtime: JournalVaultRuntime

  @State private var estimate: JournalCloudStorageEstimate?

  var body: some View {
    Section {
      NavigationLink {
        CloudStorageEstimateView(runtime: runtime)
      } label: {
        HStack {
          Label("Cloud Storage", systemImage: "icloud")

          Spacer(minLength: 0)

          if let estimate {
            Text(estimate.ownedEstimatedPayloadBytes.storageByteCountText)
              .foregroundStyle(.secondary)
          }
        }
      }
    } header: {
      Text("Storage")
    } footer: {
      Text("Shows Journal's estimate for vault data stored through CloudKit.")
    }
    .settingsListRowBackground()
    .task {
      estimate = try? runtime.cloudStorageEstimate()
    }
  }
}

/// User-facing Settings screen for Journal-owned CloudKit payload estimates.
private struct CloudStorageEstimateView: View {

  let runtime: JournalVaultRuntime
  let presentsAsSettingsPane: Bool

  @State private var loadState = CloudStorageEstimateLoadState.loading

  init(
    runtime: JournalVaultRuntime,
    presentsAsSettingsPane: Bool = false
  ) {
    self.runtime = runtime
    self.presentsAsSettingsPane = presentsAsSettingsPane
  }

  var body: some View {
    Form {
      #if os(macOS)
        if presentsAsSettingsPane {
          MacSettingsPaneHeader(
            title: "Storage",
            description: "Review estimated CloudKit payloads by type and vault.",
            systemImage: "externaldrive"
          )
        }
      #endif

      switch loadState {
      case .loading:
        CloudStorageEstimateLoadingSection()

      case .loaded(let estimate):
        CloudStorageEstimateSummarySection(estimate: estimate)
        CloudStorageEstimateBreakdownSection(estimate: estimate)
        CloudStorageEstimateVaultsSection(estimate: estimate)

      case .failed(let message):
        CloudStorageEstimateFailureSection(message: message)
      }
    }
    #if os(macOS)
      .formStyle(.grouped)
    #endif
    .scrollContentBackground(.hidden)
    .background(.background)
    .navigationTitle("Cloud Storage")
    .appInlineNavigationTitle()
    .toolbar {
      ToolbarItem(placement: .appTrailingAction) {
        Button {
          Task { await refresh() }
        } label: {
          Image(systemName: "arrow.clockwise")
        }
        .accessibilityLabel("Refresh")
      }
    }
    .task {
      await refresh()
    }
  }

  @MainActor
  private func refresh() async {
    loadState = .loading
    await runtime.refresh()

    do {
      loadState = .loaded(try runtime.cloudStorageEstimate())
    } catch {
      loadState = .failed(error.localizedDescription)
    }
  }
}

/// Loading state for the Cloud Storage estimate screen.
private enum CloudStorageEstimateLoadState {
  case loading
  case loaded(JournalCloudStorageEstimate)
  case failed(String)
}

/// Initial loading section for the Cloud Storage estimate screen.
private struct CloudStorageEstimateLoadingSection: View {

  var body: some View {
    Section {
      HStack {
        ProgressView()
        Text("Calculating")
          .foregroundStyle(.secondary)
      }
    }
    .settingsListRowBackground()
  }
}

/// Error section shown when the local estimate cannot be read.
private struct CloudStorageEstimateFailureSection: View {

  let message: String

  var body: some View {
    Section {
      Label {
        Text(message)
      } icon: {
        Image(systemName: "exclamationmark.triangle")
          .foregroundStyle(.orange)
      }
    } header: {
      Text("Could Not Calculate")
    }
    .settingsListRowBackground()
  }
}

/// High-level totals for Journal's local CloudKit storage estimate.
private struct CloudStorageEstimateSummarySection: View {

  let estimate: JournalCloudStorageEstimate

  var body: some View {
    Section {
      LabeledContent(
        "Your iCloud Quota",
        value: estimate.ownedEstimatedPayloadBytes.storageByteCountText
      )

      if estimate.participantEstimatedPayloadBytes > 0 {
        LabeledContent(
          "Shared Vaults",
          value: estimate.participantEstimatedPayloadBytes.storageByteCountText
        )
      }

      LabeledContent("Records", value: estimate.recordCount.formatted())

      LabeledContent(
        "Updated",
        value: estimate.generatedAt.formatted(date: .omitted, time: .shortened)
      )
    } header: {
      Text("Estimate")
    } footer: {
      Text(
        "CloudKit does not expose exact iCloud usage to apps. This estimate uses Journal rows and attachment byte sizes, excluding CloudKit overhead and other apps."
      )
    }
    .settingsListRowBackground()
  }
}

/// App-wide byte totals grouped by payload category and attachment modality.
private struct CloudStorageEstimateBreakdownSection: View {

  let estimate: JournalCloudStorageEstimate

  var body: some View {
    Section {
      StorageBreakdownRow(
        title: "Text and Links",
        systemImage: "text.alignleft",
        detail: nil,
        byteSize: estimate.cardBodyBytes
      )

      StorageBreakdownRow(
        title: "Media Files",
        systemImage: "paperclip",
        detail: nil,
        byteSize: estimate.mediaBytes
      )

      StorageBreakdownRow(
        title: "Audio Waveforms",
        systemImage: "waveform",
        detail: nil,
        byteSize: estimate.waveformBytes
      )

      ForEach(estimate.mediaBreakdowns) { breakdown in
        StorageBreakdownRow(
          title: breakdown.kind.storageTitle,
          systemImage: breakdown.kind.storageSystemImage,
          detail: "\(breakdown.count.formatted()) attachments",
          byteSize: breakdown.byteSize
        )
      }
    } header: {
      Text("By Type")
    }
    .settingsListRowBackground()
  }
}

/// Per-vault navigation rows for storage estimate details.
private struct CloudStorageEstimateVaultsSection: View {

  let estimate: JournalCloudStorageEstimate

  var body: some View {
    Section {
      if estimate.vaults.isEmpty {
        Text("No vaults")
          .foregroundStyle(.secondary)
      } else {
        ForEach(estimate.vaults) { vaultEstimate in
          NavigationLink {
            VaultCloudStorageEstimateDetailView(vaultEstimate: vaultEstimate)
          } label: {
            VaultStorageEstimateRow(vaultEstimate: vaultEstimate)
          }
        }
      }
    } header: {
      Text("Vaults")
    }
    .settingsListRowBackground()
  }
}

/// Compact row for one vault's estimated payload.
private struct VaultStorageEstimateRow: View {

  let vaultEstimate: JournalVaultCloudStorageEstimate

  var body: some View {
    HStack(spacing: 12) {
      SettingsVaultIconMark(icon: vaultEstimate.descriptor.icon)

      VStack(alignment: .leading, spacing: 2) {
        Text(vaultEstimate.descriptor.storageDisplayTitle)
          .foregroundStyle(.primary)
        Text(vaultEstimate.descriptor.ownership.storageTitle)
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      Spacer(minLength: 0)

      Text(vaultEstimate.estimate.estimatedPayloadBytes.storageByteCountText)
        .foregroundStyle(.secondary)
    }
  }
}

private struct SettingsVaultIconMark: View {

  let icon: VaultIcon

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 7, style: .continuous)
        .fill(.tint.opacity(0.12))

      switch icon.kind {
      case .systemImage:
        Image(systemName: icon.value)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.tint)
      case .emoji:
        Text(icon.value)
          .font(.subheadline)
      }
    }
    .frame(width: 28, height: 28)
    .accessibilityHidden(true)
  }
}

/// Detail screen for one vault's CloudKit payload estimate.
private struct VaultCloudStorageEstimateDetailView: View {

  let vaultEstimate: JournalVaultCloudStorageEstimate

  var body: some View {
    Form {
      Section {
        LabeledContent(
          "Estimated Payload",
          value: vaultEstimate.estimate.estimatedPayloadBytes.storageByteCountText
        )
        LabeledContent("Records", value: vaultEstimate.estimate.recordCount.formatted())
        LabeledContent("Storage Owner") {
          Text(vaultEstimate.descriptor.ownership.storageTitle)
        }
      } header: {
        Text("Vault")
      } footer: {
        Text(vaultEstimate.descriptor.ownership.storageQuotaNote)
      }
      .settingsListRowBackground()

      Section {
        StorageBreakdownRow(
          title: "Text and Links",
          systemImage: "text.alignleft",
          detail: nil,
          byteSize: vaultEstimate.estimate.cardBodyBytes
        )
        StorageBreakdownRow(
          title: "Media Files",
          systemImage: "paperclip",
          detail: nil,
          byteSize: vaultEstimate.estimate.mediaBytes
        )
        StorageBreakdownRow(
          title: "Audio Waveforms",
          systemImage: "waveform",
          detail: nil,
          byteSize: vaultEstimate.estimate.waveformBytes
        )
      } header: {
        Text("By Type")
      }
      .settingsListRowBackground()

      Section {
        if vaultEstimate.estimate.mediaBreakdowns.isEmpty {
          Text("No media files")
            .foregroundStyle(.secondary)
        } else {
          ForEach(vaultEstimate.estimate.mediaBreakdowns) { breakdown in
            StorageBreakdownRow(
              title: breakdown.kind.storageTitle,
              systemImage: breakdown.kind.storageSystemImage,
              detail: "\(breakdown.count.formatted()) attachments",
              byteSize: breakdown.byteSize
            )
          }
        }
      } header: {
        Text("Media")
      }
      .settingsListRowBackground()
    }
    .scrollContentBackground(.hidden)
    .background(.background)
    .navigationTitle(vaultEstimate.descriptor.storageDisplayTitle)
    .appInlineNavigationTitle()
  }
}

/// Shared row style for a storage byte total.
private struct StorageBreakdownRow: View {

  let title: LocalizedStringResource
  let systemImage: String
  let detail: String?
  let byteSize: Int

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: systemImage)
        .foregroundStyle(.tint)
        .frame(width: 24)

      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .foregroundStyle(.primary)
        if let detail {
          Text(detail)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }

      Spacer(minLength: 0)

      Text(byteSize.storageByteCountText)
        .foregroundStyle(.secondary)
    }
  }
}

extension VaultDescriptor {

  /// User-facing title for Settings, with a fallback for remotely discovered
  /// vaults whose `VaultInfo` title has not arrived yet.
  fileprivate var storageDisplayTitle: String {
    title.isEmpty ? String(localized: "Untitled Vault") : title
  }
}

extension VaultOwnership {

  /// User-facing ownership label for storage surfaces.
  fileprivate var storageTitle: LocalizedStringResource {
    switch self {
    case .owned:
      "Owned by You"
    case .participant:
      "Shared with You"
    }
  }

  /// SF Symbol that communicates who owns the storage quota.
  fileprivate var storageSystemImage: String {
    switch self {
    case .owned:
      "icloud"
    case .participant:
      "person.2"
    }
  }

  /// Explains which iCloud account is charged for this vault's CloudKit data.
  fileprivate var storageQuotaNote: LocalizedStringResource {
    switch self {
    case .owned:
      "Owned vault records are stored in your private CloudKit database and count toward your iCloud storage."
    case .participant:
      "Shared vault records are visible to you, but CloudKit charges the originating owner's iCloud storage."
    }
  }
}

extension JournalVault.Attachment.Kind {

  /// User-facing modality label for storage breakdowns.
  fileprivate var storageTitle: LocalizedStringResource {
    switch self {
    case .photo:
      "Photos"
    case .video:
      "Videos"
    case .livePhoto:
      "Live Photos"
    case .file:
      "Files"
    case .audio:
      "Audio"
    case .suggestion:
      "Suggestions"
    case .doodle:
      "Doodles"
    case .bauhaus:
      "Bauhaus"
    case .unknown:
      "Unknown Media"
    }
  }

  /// SF Symbol for storage breakdown rows.
  fileprivate var storageSystemImage: String {
    switch self {
    case .photo:
      "photo"
    case .video:
      "video"
    case .livePhoto:
      "livephoto"
    case .file:
      "doc"
    case .audio:
      "waveform"
    case .suggestion:
      "sparkles"
    case .doodle:
      "pencil.line"
    case .bauhaus:
      "square.grid.3x3"
    case .unknown:
      "questionmark.square"
    }
  }
}

extension Int {

  /// Localized file-size string for storage totals.
  fileprivate var storageByteCountText: String {
    ByteCountFormatter.string(fromByteCount: Int64(self), countStyle: .file)
  }
}

extension View {

  /// Gives iOS `Form` rows the same themed surface as Journal's custom list cells.
  ///
  /// macOS keeps the native grouped material so the independent Settings scene
  /// matches platform spacing and contrast rather than inheriting iOS row fills.
  @ViewBuilder
  func settingsListRowBackground() -> some View {
    #if os(macOS)
      self
    #else
      listRowBackground(Rectangle().fill(.appSecondaryContainer))
    #endif
  }
}

#if DEBUG
  /// Compact Settings row for the target vault runtime.
  private struct VaultRuntimeSummaryRow: View {

    let runtime: JournalVaultRuntime

    var body: some View {
      HStack(spacing: 12) {
        Image(systemName: "shippingbox")
          .font(.title3)
          .foregroundStyle(iconStyle)
          .frame(width: 28)

        VStack(alignment: .leading, spacing: 2) {
          Text("Vault Runtime")
            .foregroundStyle(.primary)
          Text(detailText)
            .font(.caption)
            .foregroundStyle(.secondary)
        }

        Spacer(minLength: 0)
      }
    }

    private var detailText: String {
      if let vault = runtime.selectedVault {
        return "\(vault.title) • \(runtime.selectedVaultState.displayTitle)"
      }
      return runtime.state.displayTitle
    }

    private var iconStyle: AnyShapeStyle {
      switch runtime.state {
      case .starting:
        AnyShapeStyle(.secondary)
      case .ready:
        AnyShapeStyle(.green)
      case .failed:
        AnyShapeStyle(.red)
      }
    }
  }

  /// Debug screen for checking that `JournalVault` is alive inside the app shell.
  private struct VaultRuntimeDebugView: View {

    let runtime: JournalVaultRuntime

    var body: some View {
      Form {
        Section {
          LabeledContent("Runtime", value: runtime.state.displayTitle)
          if let detail = runtime.state.displayDetail {
            LabeledContent("Runtime Error", value: detail)
          }
          if let resolution = runtime.lastInitialAvailabilityResolution {
            LabeledContent("Initial Availability", value: resolution.displayTitle)
            if let detail = resolution.displayDetail {
              LabeledContent("Availability Detail", value: detail)
            }
          }
          LabeledContent("Selected Vault", value: runtime.selectedVaultState.displayTitle)
          if let detail = runtime.selectedVaultState.displayDetail {
            LabeledContent("Selected Vault Error", value: detail)
          }
          LabeledContent("Vault Count", value: runtime.vaults.count.formatted())
          if let pending = runtime.selectedVault?.pendingMutationCount {
            LabeledContent("Selected Outbox", value: pending.formatted())
          }
          if let lastRefreshedAt = runtime.lastRefreshedAt {
            LabeledContent(
              "Refreshed",
              value: lastRefreshedAt.formatted(date: .omitted, time: .standard)
            )
          }
          if let lastMessage = runtime.lastMessage {
            LabeledContent("Message", value: lastMessage)
          }
        } header: {
          Text("Status")
        }
        .settingsListRowBackground()

        Section {
          let snapshot = runtime.syncObservation.snapshot

          LabeledContent("Activity", value: snapshot.displayTitle)
          databaseActivityRow("Private", activity: snapshot.privateDatabase)
          databaseActivityRow("Shared", activity: snapshot.sharedDatabase)

          if let failure = snapshot.latestFailure {
            LabeledContent("Latest Error") {
              VStack(alignment: .trailing, spacing: 2) {
                Text(failure.displayTitle)
                Text(failure.message)
                  .font(.caption)
                  .foregroundStyle(.secondary)
                  .multilineTextAlignment(.trailing)
              }
            }
          }
        } header: {
          Text("iCloud Transport")
        } footer: {
          Text(
            "Activity reflects CKSyncEngine work observed by this process. Idle and an empty selected outbox do not prove that every device has converged."
          )
        }
        .settingsListRowBackground()

        Section {
          ForEach(runtime.vaults, id: \.vaultID) { vault in
            Button {
              Task { await runtime.selectVault(vault.vaultID) }
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  Text(vault.title)
                    .foregroundStyle(.primary)
                  Text(vault.ownership.displayTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                if runtime.selectedVault?.vaultID == vault.vaultID {
                  Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
                }
              }
            }
          }
        } header: {
          Text("Vaults")
        }
        .settingsListRowBackground()

        Section {
          Button {
            Task { await runtime.refresh() }
          } label: {
            Label("Refresh", systemImage: "arrow.clockwise")
          }

          Button {
            Task { await runtime.createDebugTextCard() }
          } label: {
            Label("Write Debug Entry", systemImage: "square.and.pencil")
          }
        } header: {
          Text("Actions")
        } footer: {
          Text(
            "Debug writes go through the selected vault instance and wake the configured sync engine."
          )
        }
        .settingsListRowBackground()
      }
      .scrollContentBackground(.hidden)
      .background(.background)
      .navigationTitle("Vault Runtime")
      .appInlineNavigationTitle()
      .task { await runtime.refresh() }
    }

    @ViewBuilder
    private func databaseActivityRow(
      _ title: String,
      activity: VaultSyncObservation.DatabaseActivity
    ) -> some View {
      LabeledContent(title) {
        VStack(alignment: .trailing, spacing: 2) {
          Text(activity.displayTitle)
          if let completedAttemptTitle = activity.completedAttemptDisplayTitle {
            Text(completedAttemptTitle)
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
      }
    }
  }

  extension VaultSyncObservation.Snapshot {

    /// Developer-facing aggregate activity label for both CloudKit databases.
    fileprivate var displayTitle: String {
      switch (isFetchingChanges, isSendingChanges) {
      case (true, true):
        "Fetching & Sending"
      case (true, false):
        "Fetching"
      case (false, true):
        "Sending"
      case (false, false):
        "Idle"
      }
    }
  }

  extension VaultSyncObservation.DatabaseActivity {

    /// Developer-facing activity label for one CloudKit database.
    fileprivate var displayTitle: String {
      let fetchTitle =
        activeFetchZoneCount > 0
        ? "Fetching (\(activeFetchZoneCount) zones)"
        : "Fetching"

      switch (isFetchingChanges, isSendingChanges) {
      case (true, true):
        return "\(fetchTitle) & Sending"
      case (true, false):
        return fetchTitle
      case (false, true):
        return "Sending"
      case (false, false):
        return "Idle"
      }
    }

    /// Most recent matched fetch and send completion for this process.
    fileprivate var completedAttemptDisplayTitle: String? {
      let components = [
        lastFetchCompletedAt.map {
          "Fetched \($0.formatted(date: .omitted, time: .standard))"
        },
        lastSendCompletedAt.map {
          "Sent \($0.formatted(date: .omitted, time: .standard))"
        },
      ].compactMap { $0 }
      return components.isEmpty ? nil : components.joined(separator: " · ")
    }
  }

  extension VaultSyncObservation.Failure {

    /// Compact scope, operation, zone, and error-code summary for diagnostics.
    fileprivate var displayTitle: String {
      let scopeTitle = databaseScope == .privateDatabase ? "Private" : "Shared"
      let operationTitle = operation == .fetchingChanges ? "Fetch" : "Send"
      let zoneTitle = zoneName.map { " · \($0)" } ?? ""
      return "\(scopeTitle) \(operationTitle)\(zoneTitle) · CKError \(errorCode)"
    }
  }

  extension VaultOwnership {

    /// Developer-facing ownership label for the vault runtime debug UI.
    fileprivate var displayTitle: String {
      switch self {
      case .owned:
        "Owned"
      case .participant:
        "Participant"
      }
    }
  }
#endif

// MARK: - Previews

#if DEBUG
  #Preview {
    let vaultRuntime = JournalVaultRuntime.previewRuntime()
    NavigationStack {
      SettingsView()
    }
    .environment(vaultRuntime)
    .environment(SystemNotificationAuthorization())
    #if TINYCURVE_PROFILE && os(iOS)
      .environment(JournalUserProfile(client: .preview()))
    #endif
  }
#endif
