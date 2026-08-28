//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// Grants FIFO access to one non-overlapping asynchronous native resource.
///
/// Cancellation removes a request that has not acquired the resource yet. An
/// operation that has already started remains responsible for draining its
/// native work before the next waiter is resumed.
actor StabilizationSessionGate {

  private var isInUse = false
  private var nextWaiterID: UInt64 = 0
  private var waiters: [Waiter] = []

  /// The number of requests retained while another operation owns the gate.
  ///
  /// This is internal diagnostics used to verify prompt cancellation without
  /// exposing synchronization state through the public stabilization API.
  var waitingRequestCount: Int {
    waiters.count
  }

  /// Runs one operation after all earlier non-cancelled operations finish.
  func withExclusiveAccess<Result: Sendable>(
    _ operation: @Sendable () async throws -> Result
  ) async throws -> Result {
    try await acquire()
    defer { release() }
    try Task.checkCancellation()
    return try await operation()
  }

  private func acquire() async throws {
    try Task.checkCancellation()
    if isInUse == false {
      isInUse = true
      return
    }

    let waiterID = nextWaiterID
    nextWaiterID &+= 1
    let acquired = await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        if Task.isCancelled {
          continuation.resume(returning: false)
        } else {
          waiters.append(
            Waiter(id: waiterID, continuation: continuation)
          )
        }
      }
    } onCancel: {
      Task { await self.cancelWaiter(id: waiterID) }
    }
    guard acquired else { throw CancellationError() }
  }

  private func cancelWaiter(id: UInt64) {
    guard let index = waiters.firstIndex(where: { $0.id == id }) else {
      return
    }
    waiters.remove(at: index).continuation.resume(returning: false)
  }

  private func release() {
    guard waiters.isEmpty == false else {
      isInUse = false
      return
    }
    waiters.removeFirst().continuation.resume(returning: true)
  }

  private struct Waiter {
    let id: UInt64
    let continuation: CheckedContinuation<Bool, Never>
  }
}
