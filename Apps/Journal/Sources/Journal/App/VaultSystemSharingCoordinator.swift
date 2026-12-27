import CloudKit
import Foundation
import JournalVault
import Observation

/// Coordinates Tinycurve's process-lifetime observation of system CloudKit
/// sharing UI.
///
/// The observer is deliberately owned by ``TinycurveApp`` rather than a view:
/// a sharing service can finish after its presenting SwiftUI view has changed.
/// This type funnels successful system save and stop callbacks through
/// ``JournalVaultRuntime`` while separately tracking an initial owner-invite
/// session for contextual system-notification authorization.
@MainActor
@Observable
final class VaultSystemSharingCoordinator {

  @ObservationIgnored private let vaultRuntime: JournalVaultRuntime
  @ObservationIgnored private let systemNotificationAuthorization: SystemNotificationAuthorization
  @ObservationIgnored private let observer: CKSystemSharingUIObserver

  /// Only the currently presented initial owner-invite sheet can request
  /// notification authorization. Existing collaboration controls still refresh
  /// their UI through the system observer, but never create this session.
  @ObservationIgnored private var ownerSharePresentation: VaultOwnerSharePresentationLifecycle?

  /// A catalog refresh is in flight for this session. Keeping the session live
  /// until that refresh returns lets a late cancellation or stop callback win
  /// the race and suppress the system permission request.
  @ObservationIgnored private var pendingAuthorizationSessionID: UUID?

  /// Creates the app-scoped bridge for the Tinycurve CloudKit container.
  ///
  /// - Parameters:
  ///   - vaultRuntime: The sole application process owner of catalog and
  ///     collaboration-share state.
  ///   - systemNotificationAuthorization: The separate app-scoped owner of
  ///     contextual notification authorization.
  ///   - container: The container whose system sharing UI callbacks this
  ///     instance observes. Tests may supply a container with the same shape.
  init(
    vaultRuntime: JournalVaultRuntime,
    systemNotificationAuthorization: SystemNotificationAuthorization,
    container: CKContainer = CKContainer(identifier: VaultCloudKitContainer.identifier)
  ) {
    self.vaultRuntime = vaultRuntime
    self.systemNotificationAuthorization = systemNotificationAuthorization
    observer = CKSystemSharingUIObserver(container: container)

    observer.systemSharingUIDidSaveShareBlock = { [weak self] recordID, result in
      Task { @MainActor [weak self] in
        self?.schedule { [weak self] in
          await self?.receiveSystemShareSave(recordID: recordID, result: result)
        }
      }
    }
    observer.systemSharingUIDidStopSharingBlock = { [weak self] recordID, result in
      Task { @MainActor [weak self] in
        self?.schedule { [weak self] in
          await self?.receiveSystemSharingStop(recordID: recordID, result: result)
        }
      }
    }
  }

  @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]
  @ObservationIgnored private var isClosed = false

  private func schedule(_ operation: @escaping @MainActor () async -> Void) {
    guard !isClosed else { return }
    let id = UUID()
    tasks[id] = Task {
      defer { tasks[id] = nil }
      await operation()
    }
  }

  func shutdown() async {
    isClosed = true
    observer.systemSharingUIDidSaveShareBlock = nil
    observer.systemSharingUIDidStopSharingBlock = nil
    pendingAuthorizationSessionID = nil
    let pending = tasks.values
    for task in pending { task.cancel() }
    for task in pending { await task.value }
  }

  /// Starts tracking one initial owner-invite presentation.
  ///
  /// Starting a newer presentation replaces any unfinished one. Subsequent
  /// SwiftUI activity and dismissal callbacks carry this ID, so callbacks from
  /// the replaced presentation cannot complete the new session. CloudKit's
  /// process-wide observer is scoped only by Vault and therefore still requires
  /// the current session facts plus an authoritative catalog refresh.
  func beginOwnerSharePresentation(for vaultID: VaultID) -> UUID {
    let presentation = VaultOwnerSharePresentationLifecycle(vaultID: vaultID)
    ownerSharePresentation = presentation
    pendingAuthorizationSessionID = nil
    return presentation.id
  }

  /// Records whether the platform sharing activity completed successfully.
  ///
  /// A cancelled activity terminally discards the session even if CloudKit
  /// later reports an unrelated saved share for the same vault.
  func noteActivityCompletion(for presentationID: UUID, completed: Bool) {
    guard var presentation = matchingOwnerSharePresentation(id: presentationID) else {
      return
    }

    presentation.recordActivityCompletion(completed)
    guard presentation.isTerminal == false else {
      clearOwnerSharePresentation(id: presentationID)
      return
    }

    ownerSharePresentation = presentation
    requestNotificationAuthorizationIfReady()
  }

  /// Records that the SwiftUI share presentation has been dismissed.
  ///
  /// Dismissal and activity completion arrive in either order across platforms,
  /// so dismissal alone is intentionally non-terminal. A later explicit
  /// cancellation still clears the session; a later successful completion can
  /// combine with a confirmed system save to earn a permission request.
  func notePresentationDismissed(for presentationID: UUID) {
    guard var presentation = matchingOwnerSharePresentation(id: presentationID) else {
      return
    }

    presentation.recordPresentationDismissal()
    ownerSharePresentation = presentation
    requestNotificationAuthorizationIfReady()
  }

  /// Discards an initial owner-invite presentation after a UI-level error.
  ///
  /// The system observer may still refresh collaboration state later, but this
  /// terminal session cannot request notification authorization.
  func cancelOwnerSharePresentation(for presentationID: UUID) {
    clearOwnerSharePresentation(id: presentationID)
  }

  private func receiveSystemShareSave(
    recordID: CKRecord.ID,
    result: Result<CKShare, any Error>
  ) async {
    let vaultID = VaultID(zoneName: recordID.zoneID.zoneName)

    guard case .success(let share) = result else {
      if var presentation = ownerSharePresentation, presentation.vaultID == vaultID {
        presentation.recordSystemShareFailure()
        ownerSharePresentation = presentation
        clearOwnerSharePresentation(id: presentation.id)
      }
      return
    }

    await vaultRuntime.noteSystemSharingShareSaved(share, for: vaultID)

    guard let vaultID, var presentation = ownerSharePresentation,
      presentation.vaultID == vaultID
    else {
      return
    }

    presentation.recordSystemShareSave()
    ownerSharePresentation = presentation
    requestNotificationAuthorizationIfReady()
  }

  private func receiveSystemSharingStop(
    recordID: CKRecord.ID,
    result: Result<Void, any Error>
  ) async {
    guard case .success = result else {
      return
    }

    guard let vaultID = VaultID(zoneName: recordID.zoneID.zoneName) else {
      await vaultRuntime.refreshCollaborationShares()
      return
    }

    await vaultRuntime.noteSharingStopped(for: vaultID)

    if ownerSharePresentation?.vaultID == vaultID {
      clearOwnerSharePresentation(id: ownerSharePresentation?.id)
    }
  }

  private func requestNotificationAuthorizationIfReady() {
    guard let presentation = ownerSharePresentation,
      presentation.isReadyForNotificationAuthorization,
      pendingAuthorizationSessionID == nil
    else {
      return
    }

    let presentationID = presentation.id
    let vaultID = presentation.vaultID
    pendingAuthorizationSessionID = presentationID

    schedule { [weak self] in
      guard let self else { return }

      let refreshResult = await vaultRuntime.refreshCollaborationShares()

      guard
        pendingAuthorizationSessionID == presentationID,
        let currentPresentation = matchingOwnerSharePresentation(id: presentationID)
      else {
        if pendingAuthorizationSessionID == presentationID {
          clearOwnerSharePresentation(id: presentationID)
        }
        return
      }

      // Consume the session before invoking the system request, making all late
      // system/UI callbacks no-ops for notification authorization.
      clearOwnerSharePresentation(id: presentationID)
      await VaultOwnerNotificationAuthorizationRequest.performIfEligible(
        after: refreshResult,
        presentation: currentPresentation,
        descriptor: vaultRuntime.vaults.first(where: { $0.vaultID == vaultID }),
        requestAuthorization: {
          await systemNotificationAuthorization.requestAuthorization()
        }
      )
    }
  }

  private func matchingOwnerSharePresentation(
    id: UUID
  ) -> VaultOwnerSharePresentationLifecycle? {
    guard ownerSharePresentation?.id == id else { return nil }
    return ownerSharePresentation
  }

  private func clearOwnerSharePresentation(id: UUID?) {
    guard let id, ownerSharePresentation?.id == id else { return }
    ownerSharePresentation = nil
    if pendingAuthorizationSessionID == id {
      pendingAuthorizationSessionID = nil
    }
  }
}

/// Applies authoritative owner-share facts before invoking notification
/// authorization.
///
/// Keeping this final decision independent from CloudKit callbacks makes the
/// success, refresh-failure, owner-only, and participant rejection contract
/// deterministic to test. The caller remains responsible for session identity
/// and consumes its presentation before invoking this operation.
enum VaultOwnerNotificationAuthorizationRequest {

  /// Invokes `requestAuthorization` only for a completed initial owner share
  /// whose refreshed catalog row proves another participant exists.
  ///
  /// - Returns: `true` when the authorization operation was invoked.
  @MainActor
  @discardableResult
  static func performIfEligible(
    after refreshResult: JournalVaultRuntime.CollaborationShareRefreshResult,
    presentation: VaultOwnerSharePresentationLifecycle,
    descriptor: VaultDescriptor?,
    requestAuthorization: @MainActor () async -> Void
  ) async -> Bool {
    guard case .refreshed = refreshResult,
      presentation.isReadyForNotificationAuthorization,
      let descriptor,
      descriptor.vaultID == presentation.vaultID,
      descriptor.ownership == .owned,
      descriptor.participantCount > 1
    else {
      return false
    }

    await requestAuthorization()
    return true
  }
}

/// Orders participant share acceptance before notification authorization.
///
/// `acceptShare` must return only after the accepted shared zone's initial
/// import is complete. This boundary makes the notification-authorization
/// success and failure ordering deterministic to test.
enum VaultParticipantNotificationAuthorizationRequest {

  /// Accepts a participant share and then invokes notification authorization
  /// after the accepted Vault has completed its initial import.
  ///
  /// - Returns: `true` when the authorization operation was invoked.
  @MainActor
  @discardableResult
  static func acceptShare(
    acceptShare: @MainActor () async throws -> Void,
    requestAuthorization: @MainActor () async -> Void
  ) async throws -> Bool {
    try await acceptShare()
    await requestAuthorization()
    return true
  }
}

/// The order-independent lifecycle facts required before an owner share can
/// request Tinycurve's system notification authorization.
///
/// This is intentionally a value type without CloudKit or UI dependencies so
/// tests can lock the cancellation and late-callback contract independently of
/// the system share sheet.
struct VaultOwnerSharePresentationLifecycle: Equatable {

  /// Result of the platform sharing activity.
  enum ActivityResult: Equatable {
    /// The platform has not yet reported whether the activity completed.
    case pending

    /// The selected sharing service completed successfully.
    case completed

    /// The user cancelled the activity or the presentation reported an error.
    case cancelled
  }

  /// Unique presentation identity used to reject callbacks from older sheets.
  let id: UUID

  /// Vault whose saved share is being sent through the system activity.
  let vaultID: VaultID

  /// Most recent activity outcome, kept independent from the sheet dismissal.
  private(set) var activityResult: ActivityResult = .pending

  /// Whether SwiftUI has removed the presentation from the visible hierarchy.
  private(set) var didDismissPresentation = false

  /// Whether `CKSystemSharingUIObserver` confirmed a successful share save.
  private(set) var didObserveSystemShareSave = false

  init(id: UUID = UUID(), vaultID: VaultID) {
    self.id = id
    self.vaultID = vaultID
  }

  /// Whether the lifecycle has been explicitly cancelled and cannot recover.
  var isTerminal: Bool {
    activityResult == .cancelled
  }

  /// Whether every independent system/UI fact required for authorization is known.
  var isReadyForNotificationAuthorization: Bool {
    activityResult == .completed
      && didDismissPresentation
      && didObserveSystemShareSave
  }

  /// Records the platform activity result.
  mutating func recordActivityCompletion(_ completed: Bool) {
    guard isTerminal == false else { return }
    activityResult = completed ? .completed : .cancelled
  }

  /// Records the SwiftUI presentation boundary independently of activity state.
  mutating func recordPresentationDismissal() {
    guard isTerminal == false else { return }
    didDismissPresentation = true
  }

  /// Records a successful callback from `CKSystemSharingUIObserver`.
  mutating func recordSystemShareSave() {
    guard isTerminal == false else { return }
    didObserveSystemShareSave = true
  }

  /// Marks a failed system save as terminal before a later callback can be
  /// associated with this presentation's vault.
  mutating func recordSystemShareFailure() {
    activityResult = .cancelled
  }
}
