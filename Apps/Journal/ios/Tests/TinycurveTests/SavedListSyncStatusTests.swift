import JournalVault
import Testing

@testable import Tinycurve

@MainActor
struct SavedListSyncStatusTests {
  @Test("Concurrent send and receive stay active even with a retained error")
  func concurrentActivity() {
    #expect(
      SavedListSyncStatus(
        availability: .available, isFetching: true, isSending: true,
        hasFailure: true, pendingCount: 4
      ) == .synchronizing
    )
  }

  @Test("Unavailable transport takes precedence over a stale activity snapshot")
  func unavailableAccount() {
    #expect(
      SavedListSyncStatus(
        availability: .unavailable, isFetching: true, isSending: true,
        hasFailure: true, pendingCount: 4
      ) == .unavailable
    )
  }

  @Test("Unsent or unreadable outboxes cannot appear idle")
  func pendingAndUnknownOutboxes() {
    #expect(
      SavedListSyncStatus(
        availability: .available, isFetching: false, isSending: false,
        hasFailure: false, pendingCount: 1
      ) == .pending
    )
    #expect(
      SavedListSyncStatus(
        availability: .available, isFetching: false, isSending: false,
        hasFailure: false, pendingCount: nil
      ) == .unknown
    )
  }

  @Test("An idle transport still surfaces an unresolved failure")
  func failedAttempt() {
    #expect(
      SavedListSyncStatus(
        availability: .available, isFetching: false, isSending: false,
        hasFailure: true, pendingCount: 0
      ) == .failed
    )
  }

  @Test("A long pull cannot trigger a second refresh after the first finishes")
  func oneRefreshPerPull() {
    var state = SavedListPullRefreshState()
    state.update(isPulling: true, isThresholdReached: false)
    #expect(state.isRefreshing == false)
    state.update(isPulling: true, isThresholdReached: true)
    #expect(state.isRefreshing)
    state.finish()
    state.update(isPulling: true, isThresholdReached: true)
    #expect(state.isRefreshing == false)
    state.update(isPulling: false, isThresholdReached: false)
    state.update(isPulling: true, isThresholdReached: true)
    #expect(state.isRefreshing)
  }

  @Test("Releasing during refresh permits the next gesture after completion")
  func releaseDuringRefresh() {
    var state = SavedListPullRefreshState()
    state.update(isPulling: true, isThresholdReached: true)
    state.update(isPulling: false, isThresholdReached: false)
    #expect(state.isRefreshing)
    state.finish()
    state.update(isPulling: true, isThresholdReached: true)
    #expect(state.isRefreshing)
  }
}
