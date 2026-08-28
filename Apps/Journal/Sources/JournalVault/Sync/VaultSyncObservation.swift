import Foundation
import Observation

/// Process-local, observable facts about the CloudKit transport's current activity.
///
/// `CKSyncEngine` remains the transport coordinator and `PendingMutation` remains
/// the durable source of upload work. This object only projects delegate phases
/// into UI-safe values; an idle snapshot never claims that every device or the
/// CloudKit server has converged.
@MainActor
@Observable
public final class VaultSyncObservation {

  /// CloudKit database boundary whose activity is being observed.
  public enum DatabaseScope: String, CaseIterable, Sendable {
    /// The current account's private database, which owns locally created Vault zones.
    case privateDatabase

    /// The current account's shared database, which contains accepted Vault zones.
    case sharedDatabase
  }

  /// Transport phase that produced a diagnostic failure.
  public enum Operation: String, Sendable {
    /// Downloading or applying server changes.
    case fetchingChanges

    /// Uploading locally pending changes.
    case sendingChanges
  }

  /// Latest CloudKit failure retained for a database scope during this process.
  ///
  /// Raw `CKError` values stay inside the sync boundary. The observation keeps
  /// only stable diagnostic fields that presentation code can render safely.
  public struct Failure: Equatable, Sendable {

    /// Database whose operation reported the failure.
    public let databaseScope: DatabaseScope

    /// Fetch or send phase that reported the failure.
    public let operation: Operation

    /// Vault-zone name when the failing event identified one.
    public let zoneName: String?

    /// Numeric CloudKit error code for developer diagnostics.
    public let errorCode: Int

    /// Localized diagnostic description supplied by CloudKit.
    public let message: String

    /// Time this process received the failure callback.
    public let occurredAt: Date
  }

  /// Observable activity for one private or shared CloudKit database engine.
  public struct DatabaseActivity: Equatable, Sendable {

    /// Whether a database-level or zone-level fetch callback is currently active.
    public let isFetchingChanges: Bool

    /// Whether at least one send callback is currently active.
    public let isSendingChanges: Bool

    /// Number of distinct record zones currently inside a fetch callback pair.
    public let activeFetchZoneCount: Int

    /// Most recent matched database-level fetch completion in this process.
    public let lastFetchCompletedAt: Date?

    /// Most recent matched send completion in this process.
    public let lastSendCompletedAt: Date?

    /// Latest fetch or send failure retained for this database scope.
    public let latestFailure: Failure?

    /// Whether either a fetch or send callback is currently active.
    public var isSynchronizing: Bool {
      isFetchingChanges || isSendingChanges
    }
  }

  /// Immutable read model consumed by app and debug presentation code.
  public struct Snapshot: Equatable, Sendable {

    /// Activity emitted by the private-database engine.
    public let privateDatabase: DatabaseActivity

    /// Activity emitted by the shared-database engine.
    public let sharedDatabase: DatabaseActivity

    /// Whether either database is currently fetching changes.
    public var isFetchingChanges: Bool {
      privateDatabase.isFetchingChanges || sharedDatabase.isFetchingChanges
    }

    /// Whether either database is currently sending changes.
    public var isSendingChanges: Bool {
      privateDatabase.isSendingChanges || sharedDatabase.isSendingChanges
    }

    /// Whether any private- or shared-database transport callback is active.
    public var isSynchronizing: Bool {
      isFetchingChanges || isSendingChanges
    }

    /// Most recent matched database-level fetch completion across both engines.
    public var lastFetchCompletedAt: Date? {
      [privateDatabase.lastFetchCompletedAt, sharedDatabase.lastFetchCompletedAt]
        .compactMap { $0 }
        .max()
    }

    /// Most recent matched send completion across both engines.
    public var lastSendCompletedAt: Date? {
      [privateDatabase.lastSendCompletedAt, sharedDatabase.lastSendCompletedAt]
        .compactMap { $0 }
        .max()
    }

    /// Most recent retained failure across both database engines.
    public var latestFailure: Failure? {
      [privateDatabase.latestFailure, sharedDatabase.latestFailure]
        .compactMap { $0 }
        .max { $0.occurredAt < $1.occurredAt }
    }
  }

  /// Current process-local transport observation.
  public private(set) var snapshot: Snapshot

  @ObservationIgnored private var states: [DatabaseScope: ScopeState]

  /// Creates an idle observation for the private and shared database engines.
  public init() {
    let privateState = ScopeState()
    let sharedState = ScopeState()
    states = [
      .privateDatabase: privateState,
      .sharedDatabase: sharedState,
    ]
    snapshot = Snapshot(
      privateDatabase: privateState.activity(),
      sharedDatabase: sharedState.activity()
    )
  }

  /// Starts a fresh transient activity generation for one engine scope.
  ///
  /// An engine replacement or account change invalidates callbacks already in
  /// flight. Later mutations carrying the prior generation are ignored.
  func reset(_ databaseScope: DatabaseScope, generation: Int) {
    guard generation >= (states[databaseScope]?.generation ?? generation) else { return }
    states[databaseScope] = ScopeState(generation: generation)
    publishSnapshot()
  }

  /// Records the start of a database-level fetch callback.
  func willFetchChanges(_ databaseScope: DatabaseScope, generation: Int) {
    mutate(databaseScope, generation: generation) { state in
      state.databaseFetchDepth += 1
    }
  }

  /// Records a matched database-level fetch completion.
  func didFetchChanges(
    _ databaseScope: DatabaseScope,
    generation: Int,
    completedAt: Date = Date()
  ) {
    mutate(databaseScope, generation: generation) { state in
      guard state.databaseFetchDepth > 0 else { return false }
      state.databaseFetchDepth -= 1
      state.lastFetchCompletedAt = completedAt
      return true
    }
  }

  /// Records the start of a fetch for one record zone.
  func willFetchRecordZoneChanges(
    _ databaseScope: DatabaseScope,
    generation: Int,
    zoneName: String
  ) {
    mutate(databaseScope, generation: generation) { state in
      state.fetchDepthByZoneName[zoneName, default: 0] += 1
    }
  }

  /// Records a matched record-zone fetch completion.
  func didFetchRecordZoneChanges(
    _ databaseScope: DatabaseScope,
    generation: Int,
    zoneName: String
  ) {
    mutate(databaseScope, generation: generation) { state in
      guard let depth = state.fetchDepthByZoneName[zoneName], depth > 0 else {
        return false
      }
      if depth == 1 {
        state.fetchDepthByZoneName.removeValue(forKey: zoneName)
      } else {
        state.fetchDepthByZoneName[zoneName] = depth - 1
      }
      return true
    }
  }

  /// Records the start of a database send callback.
  func willSendChanges(_ databaseScope: DatabaseScope, generation: Int) {
    mutate(databaseScope, generation: generation) { state in
      state.sendDepth += 1
    }
  }

  /// Records a matched database send completion.
  func didSendChanges(
    _ databaseScope: DatabaseScope,
    generation: Int,
    completedAt: Date = Date()
  ) {
    mutate(databaseScope, generation: generation) { state in
      guard state.sendDepth > 0 else { return false }
      state.sendDepth -= 1
      state.lastSendCompletedAt = completedAt
      return true
    }
  }

  /// Retains the latest diagnostic failure for a current engine generation.
  func recordFailure(_ failure: Failure, generation: Int) {
    mutate(failure.databaseScope, generation: generation) { state in
      state.latestFailure = failure
    }
  }

  private func mutate(
    _ databaseScope: DatabaseScope,
    generation: Int,
    mutation: (inout ScopeState) -> Void
  ) {
    guard var state = states[databaseScope], state.generation == generation else { return }
    mutation(&state)
    states[databaseScope] = state
    publishSnapshot()
  }

  private func mutate(
    _ databaseScope: DatabaseScope,
    generation: Int,
    mutation: (inout ScopeState) -> Bool
  ) {
    guard var state = states[databaseScope], state.generation == generation else { return }
    guard mutation(&state) else { return }
    states[databaseScope] = state
    publishSnapshot()
  }

  private func publishSnapshot() {
    let privateState = states[.privateDatabase] ?? ScopeState()
    let sharedState = states[.sharedDatabase] ?? ScopeState()
    snapshot = Snapshot(
      privateDatabase: privateState.activity(),
      sharedDatabase: sharedState.activity()
    )
  }
}

// MARK: - Mutable State

extension VaultSyncObservation {

  private struct ScopeState {
    var generation = 0
    var databaseFetchDepth = 0
    var fetchDepthByZoneName: [String: Int] = [:]
    var sendDepth = 0
    var lastFetchCompletedAt: Date?
    var lastSendCompletedAt: Date?
    var latestFailure: Failure?

    func activity() -> DatabaseActivity {
      DatabaseActivity(
        isFetchingChanges: databaseFetchDepth > 0 || fetchDepthByZoneName.isEmpty == false,
        isSendingChanges: sendDepth > 0,
        activeFetchZoneCount: fetchDepthByZoneName.count,
        lastFetchCompletedAt: lastFetchCompletedAt,
        lastSendCompletedAt: lastSendCompletedAt,
        latestFailure: latestFailure
      )
    }
  }
}
