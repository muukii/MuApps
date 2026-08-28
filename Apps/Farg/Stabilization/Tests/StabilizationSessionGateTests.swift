//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Testing

@testable import FargStabilization

@Suite("VideoToolbox session serialization")
struct StabilizationSessionGateTests {

  @Test
  func queuedCancellationReleasesRetainedRequestBeforeActiveWorkFinishes() async throws {
    let gate = StabilizationSessionGate()
    let firstOperationStarted = TestLatch()
    let releaseFirstOperation = TestLatch()
    let secondOperationDidRun = TestFlag()

    let firstTask = Task {
      try await gate.withExclusiveAccess {
        await firstOperationStarted.open()
        await releaseFirstOperation.wait()
      }
    }
    await firstOperationStarted.wait()

    let secondTask = Task {
      try await gate.withExclusiveAccess {
        await secondOperationDidRun.set()
      }
    }
    for _ in 0..<1_000 {
      if await gate.waitingRequestCount == 1 { break }
      await Task.yield()
    }
    let didQueue = await gate.waitingRequestCount == 1

    secondTask.cancel()
    for _ in 0..<1_000 {
      if await gate.waitingRequestCount == 0 { break }
      await Task.yield()
    }
    let removedBeforeRelease = await gate.waitingRequestCount == 0

    await releaseFirstOperation.open()
    try await firstTask.value
    let secondResult = await secondTask.result
    let operationDidRun = await secondOperationDidRun.value

    #expect(didQueue)
    #expect(removedBeforeRelease)
    #expect(operationDidRun == false)
    switch secondResult {
    case .success:
      Issue.record("A cancelled queued request unexpectedly acquired the session.")
    case .failure(let error):
      #expect(error is CancellationError)
    }
  }
}

private actor TestLatch {
  private var isOpen = false
  private var continuations: [CheckedContinuation<Void, Never>] = []

  func wait() async {
    guard isOpen == false else { return }
    await withCheckedContinuation { continuation in
      continuations.append(continuation)
    }
  }

  func open() {
    isOpen = true
    let pendingContinuations = continuations
    continuations.removeAll()
    for continuation in pendingContinuations {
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
