//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// Limits FIFO admission to an asynchronous native resource.
///
/// Cancellation removes a request that has not acquired the resource yet. An
/// operation that has already started remains responsible for awaiting its
/// native completion before the next waiter is resumed.
actor StabilizationSessionGate {

  private let maximumConcurrentOperationCount: Int
  private var activeOperationCount = 0
  private var nextWaiterID: UInt64 = 0
  private var waiters: [Waiter] = []

  /// Creates a gate with a fixed positive admission capacity.
  init(maximumConcurrentOperationCount: Int = 1) {
    precondition(maximumConcurrentOperationCount > 0)
    self.maximumConcurrentOperationCount = maximumConcurrentOperationCount
  }

  /// The number of requests retained while another operation owns the gate.
  ///
  /// This is internal diagnostics used to verify prompt cancellation without
  /// exposing synchronization state through the public stabilization API.
  var waitingRequestCount: Int {
    waiters.count
  }

  /// Runs one operation after an earlier request releases capacity.
  func withAccess<Result: Sendable>(
    _ operation: @Sendable () async throws -> Result
  ) async throws -> Result {
    try await acquire()
    defer { release() }
    try Task.checkCancellation()
    return try await operation()
  }

  private func acquire() async throws {
    try Task.checkCancellation()
    if activeOperationCount < maximumConcurrentOperationCount {
      activeOperationCount += 1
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
      activeOperationCount -= 1
      precondition(activeOperationCount >= 0)
      return
    }
    // Transfer this capacity slot directly to the oldest queued request.
    waiters.removeFirst().continuation.resume(returning: true)
  }

  private struct Waiter {
    let id: UInt64
    let continuation: CheckedContinuation<Bool, Never>
  }
}

/// Shared native-work limit for the public analyzer and asset pipeline.
///
/// Two requests allow native work and concurrent global fitting to overlap
/// without saturating the CPU beside live Preview playback. Raising this value
/// requires physical-device playback and throughput evidence.
enum StabilizationMotionRequestPolicy {
  static let maximumInFlightPairCount = 2
}
