import CloudKitDataStack
import Foundation
import Observation

/// Tinycurve's UI projection of the integrated data stack's transport state.
///
/// This value describes process-local activity and durable work known to this
/// stack. An idle snapshot never claims that every device or CloudKit has
/// converged.
@MainActor
@Observable
public final class VaultSyncObservation {

  /// CloudKit database boundary whose activity is being observed.
  public enum DatabaseScope: String, CaseIterable, Sendable {
    case privateDatabase
    case sharedDatabase
  }

  /// Transport phase that produced a diagnostic failure.
  public enum Operation: String, Sendable {
    case fetchingChanges
    case sendingChanges
  }

  /// Latest transport-neutral failure retained for a database scope.
  public struct Failure: Equatable, Sendable {
    public let databaseScope: DatabaseScope
    public let operation: Operation
    public let zoneName: String?
    public let message: String
    public let occurredAt: Date
  }

  /// Observable activity for one private or shared database.
  public struct DatabaseActivity: Equatable, Sendable {
    public let isFetchingChanges: Bool
    public let isSendingChanges: Bool
    public let activeFetchZoneCount: Int
    public let lastFetchCompletedAt: Date?
    public let lastSendCompletedAt: Date?
    public let latestFailure: Failure?

    public var isSynchronizing: Bool {
      isFetchingChanges || isSendingChanges
    }
  }

  /// Immutable read model consumed by app and debug presentation code.
  public struct Snapshot: Equatable, Sendable {
    public let privateDatabase: DatabaseActivity
    public let sharedDatabase: DatabaseActivity

    public var isFetchingChanges: Bool {
      privateDatabase.isFetchingChanges || sharedDatabase.isFetchingChanges
    }

    public var isSendingChanges: Bool {
      privateDatabase.isSendingChanges || sharedDatabase.isSendingChanges
    }

    public var isSynchronizing: Bool {
      isFetchingChanges || isSendingChanges
    }

    public var lastFetchCompletedAt: Date? {
      [privateDatabase.lastFetchCompletedAt, sharedDatabase.lastFetchCompletedAt]
        .compactMap { $0 }
        .max()
    }

    public var lastSendCompletedAt: Date? {
      [privateDatabase.lastSendCompletedAt, sharedDatabase.lastSendCompletedAt]
        .compactMap { $0 }
        .max()
    }

    public var latestFailure: Failure? {
      [privateDatabase.latestFailure, sharedDatabase.latestFailure]
        .compactMap { $0 }
        .max { $0.occurredAt < $1.occurredAt }
    }
  }

  /// Current process-local transport observation.
  public var snapshot: Snapshot {
    Snapshot(
      privateDatabase: Self.activity(
        from: cloudDataObservation.databaseStates[.private] ?? .init(),
        scope: .privateDatabase
      ),
      sharedDatabase: Self.activity(
        from: cloudDataObservation.databaseStates[.shared] ?? .init(),
        scope: .sharedDatabase
      )
    )
  }

  @ObservationIgnored private let cloudDataObservation: CloudDataSyncObservation

  /// Wraps the package stack's single observable source of transport truth.
  public init(cloudDataObservation: CloudDataSyncObservation) {
    self.cloudDataObservation = cloudDataObservation
  }

  private static func activity(
    from state: CloudDataDatabaseSyncState,
    scope: DatabaseScope
  ) -> DatabaseActivity {
    DatabaseActivity(
      isFetchingChanges: state.isFetchingChanges,
      isSendingChanges: state.isSendingChanges,
      activeFetchZoneCount: state.activeFetchCount,
      lastFetchCompletedAt: state.lastSuccessfulFetchAt,
      lastSendCompletedAt: state.lastSuccessfulSendAt,
      latestFailure: state.latestError.map { error in
        Failure(
          databaseScope: scope,
          operation: error.operation.localizedCaseInsensitiveContains("send")
            ? .sendingChanges : .fetchingChanges,
          zoneName: error.zoneName,
          message: error.message,
          occurredAt: error.occurredAt
        )
      }
    )
  }
}
