import JournalVault
import PullingControl
import SwiftUI

/// Observes sync independently of Home's entry tree and refreshes its Vault's
/// cached outbox count when transport activity changes.
struct SavedListSyncPullControl: View {
  let vault: VaultInstance
  let onRefresh: @MainActor @Sendable () async -> Void

  @Environment(JournalVaultRuntime.self) private var runtime

  var body: some View {
    let snapshot = runtime.syncObservation.snapshot
    let status = SavedListSyncStatus(
      availability: runtime.syncObservation.availability,
      isFetching: snapshot.isFetchingChanges,
      isSending: snapshot.isSendingChanges,
      hasFailure: snapshot.privateDatabase.hasUnresolvedFailure
        || snapshot.sharedDatabase.hasUnresolvedFailure,
      pendingCount: vault.pendingMutationCount
    )

    SavedListSyncPullContent(status: status, onRefresh: onRefresh)
      .onChange(of: snapshot, initial: true) { _, _ in
        vault.refreshPendingMutationCount()
      }
  }
}

/// User-facing process-wide transport state. Pending uploads refer only to the
/// selected Vault; an idle transport never implies all devices are up to date.
enum SavedListSyncStatus: Equatable {
  case offline
  case starting
  case unavailable
  case fetching
  case sending
  case synchronizing
  case failed
  case pending
  case unknown
  case idle

  init(
    availability: VaultSyncObservation.Availability,
    isFetching: Bool,
    isSending: Bool,
    hasFailure: Bool,
    pendingCount: Int?
  ) {
    switch availability {
    case .offline:
      self = .offline
    case .starting:
      self = .starting
    case .unavailable:
      self = .unavailable
    case .available:
      if isFetching {
        self = isSending ? .synchronizing : .fetching
      } else if isSending {
        self = .sending
      } else if hasFailure {
        self = .failed
      } else if let pendingCount {
        self = pendingCount > 0 ? .pending : .idle
      } else {
        self = .unknown
      }
    }
  }

  var title: LocalizedStringResource {
    switch self {
    case .offline: "iCloud Sync Is Off"
    case .starting: "Connecting to iCloud…"
    case .unavailable: "iCloud Unavailable"
    case .fetching: "Receiving from iCloud…"
    case .sending: "Sending to iCloud…"
    case .synchronizing: "Syncing with iCloud…"
    case .failed: "iCloud Sync Encountered an Error"
    case .pending: "This Vault Has Changes Waiting to Upload"
    case .unknown: "Sync Status Unavailable"
    case .idle: "No Pending Uploads in This Vault"
    }
  }

  var isActive: Bool {
    switch self {
    case .starting, .fetching, .sending, .synchronizing: true
    case .offline, .unavailable, .failed, .pending, .unknown, .idle: false
    }
  }

  var symbol: String {
    switch self {
    case .offline: "icloud.slash"
    case .unavailable, .failed, .unknown: "exclamationmark.icloud"
    case .pending: "icloud.and.arrow.up"
    case .starting, .fetching, .sending, .synchronizing, .idle: "icloud"
    }
  }
}

/// One threshold crossing schedules one view-lifetime refresh. The gesture must
/// return to rest before another crossing can request work.
struct SavedListPullRefreshState {
  private(set) var isRefreshing = false
  private var hasTriggered = false
  private var isPulling = false

  mutating func update(isPulling: Bool, isThresholdReached: Bool) {
    self.isPulling = isPulling
    guard isRefreshing == false else { return }
    if isPulling == false {
      hasTriggered = false
    } else if isThresholdReached && hasTriggered == false {
      hasTriggered = true
      isRefreshing = true
    }
  }

  mutating func finish() {
    isRefreshing = false
    if isPulling == false {
      hasTriggered = false
    }
  }
}

/// The library owns pull geometry; this content owns only the refresh lifetime
/// and status presentation, without replacing Home's ScrollView or row IDs.
private struct SavedListSyncPullContent: View {
  let status: SavedListSyncStatus
  let onRefresh: @MainActor @Sendable () async -> Void

  @Environment(\.accessibilityReduceMotion) private var reducesMotion
  @ScaledMetric(relativeTo: .caption) private var threshold: CGFloat = 80
  @State private var refreshState = SavedListPullRefreshState()

  var body: some View {
    PullingControl(
      threshold: threshold,
      isExpanding: refreshState.isRefreshing,
      onChange: { context in
        refreshState.update(
          isPulling: context.isPulling,
          isThresholdReached: context.isThresholdReached
        )
      }
    ) { context in
      HStack(spacing: 8) {
        if status.isActive {
          ProgressView()
            .controlSize(.small)
            .accessibilityHidden(true)
        } else {
          Image(systemName: status.symbol)
            .accessibilityHidden(true)
        }
        Text(status.title)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
      .font(.caption)
      .foregroundStyle(.secondary)
      .padding(.horizontal, 20)
      .frame(maxWidth: .infinity)
      .opacity(refreshState.isRefreshing ? 1 : context.progress)
      .accessibilityElement(children: .combine)
      .accessibilityHidden(context.isPulling == false && refreshState.isRefreshing == false)
    }
    .clipped()
    .task(id: refreshState.isRefreshing) {
      guard refreshState.isRefreshing else { return }
      defer {
        withAnimation(reducesMotion ? nil : .smooth) {
          refreshState.finish()
        }
      }
      await onRefresh()
    }
  }
}

#Preview("Sync Pull Control") {
  @Previewable @State var status: SavedListSyncStatus = .idle
  @Previewable @State var showsEntries = true

  NavigationStack {
    ScrollView {
      VStack(spacing: 0) {
        SavedListSyncPullContent(status: status) {
          try? await Task.sleep(for: .seconds(1))
        }
        if showsEntries {
          LazyVStack(spacing: 20) {
            ForEach(0..<20) { index in
              Text("Entry \(index + 1)")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
          }
        }
      }
    }
    .scrollBounceBehavior(.always, axes: .vertical)
    .navigationTitle("Sync Status")
    .toolbar {
      Menu("State") {
        Button("Idle") { status = .idle }
        Button("Receiving") { status = .fetching }
        Button("Sending") { status = .sending }
        Button("Pending") { status = .pending }
        Button("Error") { status = .failed }
        Button("Unavailable") { status = .unavailable }
        Toggle("Entries", isOn: $showsEntries)
      }
    }
  }
}
