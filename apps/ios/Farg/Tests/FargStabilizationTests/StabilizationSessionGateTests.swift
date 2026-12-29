//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation
import Testing

@testable import FargStabilization

@Suite("VideoToolbox session serialization")
struct StabilizationSessionGateTests {

  @Test
  func operationsRunOneAtATimeInFIFOOrder() async throws {
    let gate = StabilizationSessionGate()
    let recorder = GateOperationRecorder()
    let firstStarted = TestLatch()
    let releaseFirst = TestLatch()

    let first = Task {
      try await gate.withAccess {
        await recorder.begin(0)
        await firstStarted.open()
        await releaseFirst.wait()
        await recorder.end(0)
      }
    }
    await firstStarted.wait()

    let second = Task {
      try await gate.withAccess {
        await recorder.begin(1)
        await recorder.end(1)
      }
    }
    try await waitUntilWaitingRequestCount(1, gate: gate)

    let third = Task {
      try await gate.withAccess {
        await recorder.begin(2)
        await recorder.end(2)
      }
    }
    try await waitUntilWaitingRequestCount(2, gate: gate)

    await releaseFirst.open()
    try await first.value
    try await second.value
    try await third.value

    #expect(await recorder.startOrder == [0, 1, 2])
    #expect(await recorder.maximumActiveCount == 1)
  }

  @Test
  func configuredCapacityRunsTwoOperationsAndQueuesTheThird() async throws {
    let gate = StabilizationSessionGate(maximumConcurrentOperationCount: 2)
    let recorder = GateOperationRecorder()
    let firstStarted = TestLatch()
    let secondStarted = TestLatch()
    let releaseActiveOperations = TestLatch()

    let first = Task {
      try await gate.withAccess {
        await recorder.begin(0)
        await firstStarted.open()
        await releaseActiveOperations.wait()
        await recorder.end(0)
      }
    }
    await firstStarted.wait()

    let second = Task {
      try await gate.withAccess {
        await recorder.begin(1)
        await secondStarted.open()
        await releaseActiveOperations.wait()
        await recorder.end(1)
      }
    }
    await secondStarted.wait()

    let third = Task {
      try await gate.withAccess {
        await recorder.begin(2)
        await recorder.end(2)
      }
    }
    try await waitUntilWaitingRequestCount(1, gate: gate)

    #expect(await recorder.maximumActiveCount == 2)
    await releaseActiveOperations.open()
    try await first.value
    try await second.value
    try await third.value

    #expect(await recorder.startOrder == [0, 1, 2])
    #expect(await recorder.maximumActiveCount == 2)
  }

  @Test
  func cancellingAQueuedOperationRemovesItWithoutBlockingTheNextWaiter() async throws {
    let gate = StabilizationSessionGate()
    let firstStarted = TestLatch()
    let releaseFirst = TestLatch()
    let cancelledOperationRan = TestFlag()
    let successorRan = TestFlag()

    let first = Task {
      try await gate.withAccess {
        await firstStarted.open()
        await releaseFirst.wait()
      }
    }
    await firstStarted.wait()

    let cancelled = Task {
      try await gate.withAccess {
        await cancelledOperationRan.set()
      }
    }
    try await waitUntilWaitingRequestCount(1, gate: gate)
    cancelled.cancel()

    switch await cancelled.result {
    case .success:
      Issue.record("A cancelled queued operation unexpectedly ran.")
    case .failure(let error):
      #expect(error is CancellationError)
    }
    #expect(await cancelledOperationRan.value == false)
    #expect(await gate.waitingRequestCount == 0)

    let successor = Task {
      try await gate.withAccess {
        await successorRan.set()
      }
    }
    try await waitUntilWaitingRequestCount(1, gate: gate)

    await releaseFirst.open()
    try await first.value
    try await successor.value

    #expect(await successorRan.value)
    #expect(await gate.waitingRequestCount == 0)
  }

  private func waitUntilWaitingRequestCount(
    _ expectedCount: Int,
    gate: StabilizationSessionGate
  ) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(1))
    while await gate.waitingRequestCount != expectedCount {
      guard clock.now < deadline else {
        Issue.record("The session gate did not reach the expected waiter count.")
        return
      }
      try await Task.sleep(for: .milliseconds(1))
    }
  }
}

private actor GateOperationRecorder {
  private(set) var startOrder: [Int] = []
  private(set) var maximumActiveCount = 0
  private var activeCount = 0

  func begin(_ index: Int) {
    startOrder.append(index)
    activeCount += 1
    maximumActiveCount = max(maximumActiveCount, activeCount)
  }

  func end(_ index: Int) {
    precondition(startOrder.contains(index))
    activeCount -= 1
  }
}

private actor TestLatch {
  private var isOpen = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func wait() async {
    guard isOpen == false else { return }
    await withCheckedContinuation { continuation in
      waiters.append(continuation)
    }
  }

  func open() {
    guard isOpen == false else { return }
    isOpen = true
    let continuations = waiters
    waiters.removeAll()
    for continuation in continuations {
      continuation.resume()
    }
  }
}

private actor TestFlag {
  private(set) var value = false

  func set() {
    value = true
  }
}
