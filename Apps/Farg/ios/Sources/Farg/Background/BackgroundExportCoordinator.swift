//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BackgroundTasks
import ContinuedTaskManager
import FargMedia
import FargMotionBlur
import Foundation
import OSLog

/// Queue dependency for admitting one attempt at a bounded render capacity.
///
/// Any predecessor may release the next slot, so capacity greater than one
/// tracks a required completion count rather than pinning the dependency to a
/// fixed subset of earlier attempts.
nonisolated struct VideoRenderAdmissionDependency: Equatable, Sendable {

  let predecessorAttemptIDs: [UUID]
  let requiredCompletionCount: Int

  init(
    predecessorAttemptIDs: [UUID],
    renderCapacity: Int
  ) {
    precondition(renderCapacity > 0)
    self.predecessorAttemptIDs = predecessorAttemptIDs
    requiredCompletionCount = max(
      predecessorAttemptIDs.count - (renderCapacity - 1),
      0
    )
  }

  /// Returns truthful aggregate progress for the completions still needed.
  func snapshot(
    progressByAttemptID: [UUID: Double]
  ) -> (fraction: Double, videosAhead: Int)? {
    guard requiredCompletionCount > 0 else { return nil }
    let progressValues = predecessorAttemptIDs.map {
      min(max(progressByAttemptID[$0] ?? 1, 0), 1)
    }
    let mostAdvanced =
      progressValues
      .sorted(by: >)
      .prefix(requiredCompletionCount)
    let fraction =
      mostAdvanced.reduce(0, +) / Double(requiredCompletionCount)
    let completedCount = progressValues.count { $0 >= 1 }
    return (
      fraction,
      max(requiredCompletionCount - completedCount, 0)
    )
  }
}

/// Decides whether one export can obtain every background resource it needs.
///
/// A default continued-processing task provides CPU and network execution, but
/// it does not grant GPU access. Motion Blur must therefore remain foreground
/// work on devices that do not advertise the optional GPU resource.
nonisolated enum VideoExportBackgroundResourceDecision: Equatable, Sendable {
  /// Submit without an optional system resource requirement.
  case submitWithDefaultResources
  /// Submit only when the system grants background GPU access.
  case submitRequiringGPU
  /// Run in the foreground and explain why leaving Färg is unsafe.
  case foreground(VideoExportBackgroundStartError)

  static func resolve(
    isMotionBlurEnabled: Bool,
    supportedResources: BGContinuedProcessingTaskRequest.Resources
  ) -> Self {
    if supportedResources.contains(.gpu) {
      return .submitRequiringGPU
    }
    if isMotionBlurEnabled {
      return .foreground(.motionBlurRequiresForeground)
    }
    return .submitWithDefaultResources
  }
}

/// Owns one picker-ordered export session while each video receives an
/// independent `BGContinuedProcessingTask`.
///
/// Continued-processing tasks provide system runtime, progress, and individual
/// expiration. Actual encoding concurrency is independently bounded by
/// `VideoRenderResourceGate`, whose production capacity is currently one.
@MainActor
final class BackgroundExportCoordinator {

  /// Permitted wildcard prefix declared in Farg's Info.plist.
  static let taskIdentifierPrefix = "app.muukii.farg.export"

  private let directory: URL
  private var isClosed = false
  private var submissions: [UUID: Task<Void, Never>] = [:]

  private static let logger = Logger(
    subsystem: "app.muukii.farg",
    category: "BackgroundExport"
  )

  private let jobRunner: VideoExportJobRunner
  private let maximumConcurrentRenders: Int
  private var session: VideoExportSessionModel?
  private let continuedTasks = ContinuedTaskManager(
    identifierPrefix: "app.muukii.farg.export"
  )
  private var jobsByAttemptID: [UUID: VideoExportJob] = [:]
  private var controlsByAttemptID: [UUID: ExportAttemptControl] = [:]
  private var systemRelaysByAttemptID: [UUID: ContinuedProcessingTaskRelay] = [:]
  /// The lease-holding library jobs; each keeps its system request until the
  /// attempt settles, or withdraws it while still queued.
  private var leaseJobsByAttemptID: [UUID: ContinuedTaskManager.Job<Bool>] = [:]
  private var pendingAttemptIDs: [UUID] = []
  private var scheduledAttemptIDs: Set<UUID> = []
  private var unsettledAttemptOrder: [UUID] = []
  private var admissionDependenciesByAttemptID: [UUID: VideoRenderAdmissionDependency] = [:]
  private var renderProgressByAttemptID: [UUID: Double] = [:]
  private var isCancellingAll = false
  private var manualSaveTasks: [UUID: Task<Void, Never>] = [:]

  init(
    directory: URL,
    jobRunner: VideoExportJobRunner = VideoExportJobRunner(
      exporter: ParametricVideoExporter(),
      renderGate: .shared,
      saveToPhotos: PhotoLibrarySaver.save
    ),
    maximumConcurrentRenders: Int = VideoRenderResourceGate.productionCapacity
  ) {
    precondition(maximumConcurrentRenders > 0)
    self.directory = directory
    self.jobRunner = jobRunner
    self.maximumConcurrentRenders = maximumConcurrentRenders
  }

  // MARK: - Session

  /// Creates app-owned work and foreground-submits every per-video lease.
  ///
  /// Submission remains inside the initiating foreground action. Actual renders
  /// enter the ordered app scheduler independently of handler delivery.
  @discardableResult
  func start(session: VideoExportSessionModel) -> Bool {
    guard
      !isClosed,
      self.session == nil,
      isCancellingAll == false,
      session.items.isEmpty == false
    else {
      return false
    }

    self.session = session
    cleanupExportsDirectory()

    for item in session.items {
      startNewAttempt(for: item, in: session)
    }
    scheduleWaitingAttempts()
    return true
  }

  /// Discards only a fully-drained session.
  ///
  /// Active teardown must go through `cancelAllAndWait()` first so preview
  /// reconstruction never overlaps an AVFoundation or Photos operation.
  @discardableResult
  func discardSettledSession(sessionID: UUID) -> Bool {
    guard
      session?.id == sessionID,
      session?.isSettled == true,
      session?.hasManualPhotosSaveInProgress == false,
      jobsByAttemptID.isEmpty,
      controlsByAttemptID.isEmpty,
      systemRelaysByAttemptID.isEmpty,
      pendingAttemptIDs.isEmpty,
      scheduledAttemptIDs.isEmpty,
      unsettledAttemptOrder.isEmpty,
      manualSaveTasks.isEmpty
    else {
      return false
    }
    admissionDependenciesByAttemptID.removeAll()
    renderProgressByAttemptID.removeAll()
    session = nil
    return true
  }

  /// Safety path for a sheet removed by its parent rather than its Done action.
  func cancelAndDiscardCurrentSession() async {
    guard let sessionID = session?.id else { return }
    await cancelAllAndWait()
    _ = discardSettledSession(sessionID: sessionID)
  }

  func shutdown() async {
    isClosed = true
    let leases = leaseJobsByAttemptID.values
    await cancelAndDiscardCurrentSession()
    for submission in submissions.values { await submission.value }
    for lease in leases { _ = try? await lease.value }
  }

  /// Retries only one failed or cancelled row with a new attempt identity.
  func retry(itemID: VideoClip.ID) {
    guard
      !isClosed,
      isCancellingAll == false,
      let session,
      let item = session.item(id: itemID),
      item.canRetry
    else {
      return
    }
    startNewAttempt(for: item, in: session)
    scheduleWaitingAttempts()
  }

  // MARK: - Cancellation

  /// Cancels one item and waits for its AVFoundation resources to drain.
  func cancelAndWait(itemID: VideoClip.ID) async {
    guard
      let session,
      let item = session.item(id: itemID),
      let attempt = item.attempt,
      item.isTerminal == false
    else {
      return
    }

    guard let control = controlsByAttemptID[attempt.id] else {
      item.markCancelling(attemptID: attempt.id, origin: .user)
      leaseJobsByAttemptID[attempt.id]?.cancel()
      finishCancelled(
        sessionID: session.id,
        itemID: item.id,
        attemptID: attempt.id,
        path: attempt.path,
        origin: .user
      )
      return
    }

    // Publish cancellation to the worker before changing presentation state,
    // so a concurrent completion cannot commit success in between.
    let cancellationWon = control.requestCancellation(origin: .user)
    if cancellationWon {
      item.markCancelling(attemptID: attempt.id, origin: .user)
      leaseJobsByAttemptID[attempt.id]?.cancel()
    }
    if control.hasAttachedTask {
      await control.wait()
    } else if cancellationWon {
      finishCancelled(
        sessionID: session.id,
        itemID: item.id,
        attemptID: attempt.id,
        path: attempt.path,
        origin: .user
      )
    }
  }

  /// Cancels all nonterminal items before awaiting any one media drain.
  func cancelAllAndWait() async {
    guard let session else { return }
    isCancellingAll = true
    defer {
      isCancellingAll = false
      scheduleWaitingAttempts()
    }

    let attempts = session.items.compactMap {
      item -> (VideoExportItemModel, VideoExportItemModel.Attempt)? in
      guard item.isTerminal == false, let attempt = item.attempt else {
        return nil
      }
      return (item, attempt)
    }

    var runningControls: [ExportAttemptControl] = []
    for (item, attempt) in attempts {
      if let control = controlsByAttemptID[attempt.id] {
        let cancellationWon = control.requestCancellation(origin: .user)
        if cancellationWon {
          item.markCancelling(attemptID: attempt.id, origin: .user)
          leaseJobsByAttemptID[attempt.id]?.cancel()
        }
        if control.hasAttachedTask {
          runningControls.append(control)
        } else if cancellationWon {
          finishCancelled(
            sessionID: session.id,
            itemID: item.id,
            attemptID: attempt.id,
            path: attempt.path,
            origin: .user
          )
        }
      } else {
        item.markCancelling(attemptID: attempt.id, origin: .user)
        leaseJobsByAttemptID[attempt.id]?.cancel()
        finishCancelled(
          sessionID: session.id,
          itemID: item.id,
          attemptID: attempt.id,
          path: attempt.path,
          origin: .user
        )
      }
    }

    await withTaskGroup(of: Void.self) { group in
      for control in runningControls {
        group.addTask {
          await control.wait()
        }
      }
    }

    let manualSaves = Array(manualSaveTasks.values)
    await withTaskGroup(of: Void.self) { group in
      for task in manualSaves {
        group.addTask {
          await task.value
        }
      }
    }
  }

  // MARK: - Photos recovery

  /// Retries Photos import without rerendering the already-shareable movie.
  func saveToPhotos(itemID: VideoClip.ID) {
    guard
      !isClosed,
      isCancellingAll == false,
      let session,
      let item = session.item(id: itemID),
      let save = item.beginManualPhotosSave()
    else {
      return
    }

    session.beginManualPhotosSave()
    let task = Task {
      do {
        try await PhotoLibrarySaver.save(videoAt: save.url)
        item.finishManualPhotosSave(
          attemptID: save.attemptID,
          result: .success(())
        )
      } catch {
        item.finishManualPhotosSave(
          attemptID: save.attemptID,
          result: .failure(error)
        )
      }
      session.finishManualPhotosSave()
      manualSaveTasks.removeValue(forKey: save.attemptID)
    }
    manualSaveTasks[save.attemptID] = task
  }

  // MARK: - Attempt submission

  private func startNewAttempt(
    for item: VideoExportItemModel,
    in session: VideoExportSessionModel
  ) {
    let attemptID = UUID()
    let outputURL = makeOutputURL(
      position: item.position,
      attemptID: attemptID
    )
    guard
      let attempt = item.beginAttempt(
        id: attemptID,
        outputURL: outputURL
      )
    else {
      return
    }
    session.markAttemptStarted(itemID: item.id)

    let job = VideoExportJob(
      sessionID: session.id,
      itemID: item.id,
      attemptID: attempt.id,
      position: item.position,
      displayName: item.displayName,
      source: item.source,
      colorInfo: item.colorInfo,
      recipe: item.recipe,
      outputURL: attempt.outputURL
    )
    let control = ExportAttemptControl()
    let admissionDependency = VideoRenderAdmissionDependency(
      predecessorAttemptIDs: unsettledAttemptOrder,
      renderCapacity: maximumConcurrentRenders
    )
    let initialDependencySnapshot = admissionDependency.snapshot(
      progressByAttemptID: renderProgressByAttemptID
    )
    let systemRelay = ContinuedProcessingTaskRelay(
      displayName: job.displayName,
      waitingVideosAhead:
        initialDependencySnapshot?.videosAhead
        ?? admissionDependency.requiredCompletionCount
    )
    if let initialDependencySnapshot {
      systemRelay.updateWaitingProgress(
        predecessorFraction: initialDependencySnapshot.fraction,
        videosAhead: initialDependencySnapshot.videosAhead
      )
    }

    jobsByAttemptID[attempt.id] = job
    controlsByAttemptID[attempt.id] = control
    systemRelaysByAttemptID[attempt.id] = systemRelay
    admissionDependenciesByAttemptID[attempt.id] = admissionDependency
    renderProgressByAttemptID[attempt.id] = 0
    unsettledAttemptOrder.append(attempt.id)

    // Lease submission is asynchronous; render admission waits for its
    // execution path so a preparing attempt cannot be scheduled early.
    submissions[attempt.id] = Task {
      defer { submissions[attempt.id] = nil }
      guard jobsByAttemptID[attempt.id] != nil else { return }
      let path = await submitSystemLease(
        job: job,
        control: control,
        relay: systemRelay
      )
      guard let path, jobsByAttemptID[attempt.id] != nil else { return }
      pendingAttemptIDs.append(attempt.id)
      item.markWaitingForRenderSlot(
        attemptID: attempt.id,
        path: path
      )
      scheduleWaitingAttempts()
      updateWaitingSystemProgress()
    }
  }

  /// Foreground-submits one per-video lease without transferring work ownership.
  ///
  /// The lease job holds only the system request: when the system launches it,
  /// the operation binds the relay to the launched task's presentation and
  /// suspends until the attempt settles. Expiration arrives as cancellation and
  /// becomes a system-origin cancellation of the attempt.
  private func submitSystemLease(
    job: VideoExportJob,
    control: ExportAttemptControl,
    relay: ContinuedProcessingTaskRelay
  ) async -> VideoExportExecutionPath? {
    let resourceDecision =
      VideoExportBackgroundResourceDecision.resolve(
        isMotionBlurEnabled: job.recipe.motionBlur.isEnabled,
        supportedResources: BGTaskScheduler.supportedResources
      )
    let requiredResources: BackgroundTaskRequiredResources
    switch resourceDecision {
    case .foreground(let error):
      Self.logger.notice("\(error.localizedDescription, privacy: .public)")
      let path = VideoExportExecutionPath.foreground(error)
      control.setExecutionPath(path)
      return path

    case .submitWithDefaultResources:
      requiredResources = []
      Self.logger.notice(
        "Background GPU is unavailable; submitting \(job.attemptID, privacy: .public) with default resources."
      )
    case .submitRequiringGPU:
      requiredResources = .gpu
    }

    let initialPresentation = relay.currentSnapshot()
    let sessionID = job.sessionID
    let itemID = job.itemID
    let attemptID = job.attemptID
    let leaseJob = await continuedTasks.submit(
      title: initialPresentation.title,
      subtitle: initialPresentation.subtitle,
      strategy: .queue,
      requiredResources: requiredResources
    ) { [weak self, control, relay] context in
      relay.attach(context)
      let didSucceed = await control.waitForSettlement()
      if Task.isCancelled {
        // The lease ended by expiration or withdrawal; translate it into a
        // system cancellation unless a user cancellation already won.
        if control.requestCancellation(origin: .system) {
          await self?.handleSystemCancellation(
            sessionID: sessionID,
            itemID: itemID,
            attemptID: attemptID
          )
        }
        // Keep the system task alive while the media worker drains its
        // AVFoundation and Photos resources.
        await control.wait()
        throw CancellationError()
      }
      guard didSucceed else {
        throw ExportLeaseEndedUnsuccessfully()
      }
      return true
    }
    // Cancellation can settle the attempt while the manager submits its lease.
    guard jobsByAttemptID[attemptID] != nil else {
      leaseJob.cancel()
      _ = try? await leaseJob.value
      return nil
    }
    relay.attachJob(leaseJob)
    leaseJobsByAttemptID[attemptID] = leaseJob

    let path: VideoExportExecutionPath
    if case .unavailable(let error) = leaseJob.backgroundState {
      let startError = VideoExportBackgroundStartError(
        submissionError: error
      )
      Self.logger.error("\(startError.localizedDescription, privacy: .public)")
      path = .foreground(startError)
    } else {
      path = .background
    }
    control.setExecutionPath(path)
    return path
  }

  // MARK: - Ordered app scheduler

  private func scheduleWaitingAttempts() {
    guard isCancellingAll == false else { return }

    while scheduledAttemptIDs.count < maximumConcurrentRenders,
      pendingAttemptIDs.isEmpty == false
    {
      let attemptID = pendingAttemptIDs.removeFirst()
      guard
        let job = jobsByAttemptID[attemptID],
        let control = controlsByAttemptID[attemptID],
        let systemRelay = systemRelaysByAttemptID[attemptID],
        control.isCancellationRequested == false,
        canRun(job: job)
      else {
        continue
      }
      scheduledAttemptIDs.insert(attemptID)
      startWork(
        job: job,
        control: control,
        systemRelay: systemRelay
      )
    }
    updateWaitingSystemProgress()
  }

  private func canRun(job: VideoExportJob) -> Bool {
    guard
      session?.id == job.sessionID,
      let item = session?.item(id: job.itemID),
      let attempt = item.attempt,
      attempt.id == job.attemptID,
      case .active = attempt.state
    else {
      return false
    }
    return true
  }

  /// Commits app-side render admission without waiting for handler delivery.
  private func admitRender(
    job: VideoExportJob,
    control: ExportAttemptControl,
    relay: ContinuedProcessingTaskRelay
  ) throws -> VideoExportExecutionPath {
    guard
      control.isCancellationRequested == false,
      let path = control.executionPath,
      canRun(job: job)
    else {
      throw CancellationError()
    }
    relay.beginRendering()
    return path
  }

  // MARK: - Work

  private func startWork(
    job: VideoExportJob,
    control: ExportAttemptControl,
    systemRelay: ContinuedProcessingTaskRelay
  ) {
    guard canRun(job: job) else {
      return
    }

    let progressEmitter = ItemProgressEmitter(
      systemRelay: systemRelay
    ) { [weak self] path, renderFraction in
      Task { @MainActor [weak self] in
        self?.updateRendering(
          job: job,
          path: path,
          fraction: renderFraction
        )
      }
    }
    let runner = jobRunner
    let coordinator = self

    // Handler delivery does not start this app-owned task. The ordered session
    // scheduler starts it, then the process gate arbitrates other entry points.
    let work = Task.detached(priority: .userInitiated) {
      do {
        let outcome = try await runner.run(
          job: job,
          onRenderAdmission: {
            try Task.checkCancellation()
            return try await coordinator.admitRender(
              job: job,
              control: control,
              relay: systemRelay
            )
          },
          onPhase: { phase, path in
            if case .savingToPhotos = phase {
              progressEmitter.markSavingToPhotos()
            }
            await coordinator.updatePhase(
              phase,
              job: job,
              path: path
            )
          },
          onRenderProgress: { path, fraction in
            progressEmitter.update(
              path: path,
              renderFraction: fraction
            )
          }
        )
        if let origin = control.resolveCompletion() {
          Self.removeFile(job.outputURL)
          await coordinator.finishCancelled(
            sessionID: job.sessionID,
            itemID: job.itemID,
            attemptID: job.attemptID,
            path: outcome.path,
            origin: origin
          )
        } else {
          progressEmitter.complete()
          _ = await coordinator.finishExported(
            job: job,
            path: outcome.path,
            photos: outcome.photos
          )
        }
      } catch is CancellationError {
        Self.removeFile(job.outputURL)
        let origin =
          control.resolveCompletion(
            defaultCancellationOrigin: .system
          ) ?? .system
        await coordinator.finishCancelled(
          sessionID: job.sessionID,
          itemID: job.itemID,
          attemptID: job.attemptID,
          path: control.executionPath,
          origin: origin
        )
      } catch {
        Self.removeFile(job.outputURL)
        if let origin = control.resolveCompletion() {
          await coordinator.finishCancelled(
            sessionID: job.sessionID,
            itemID: job.itemID,
            attemptID: job.attemptID,
            path: control.executionPath,
            origin: origin
          )
        } else {
          await coordinator.finishFailed(
            job: job,
            path: control.executionPath,
            message: error.localizedDescription
          )
        }
      }
    }
    control.attach(work)
  }

  private func updatePhase(
    _ phase: VideoExportJobRunner.Phase,
    job: VideoExportJob,
    path: VideoExportExecutionPath
  ) {
    guard
      session?.id == job.sessionID,
      let item = session?.item(id: job.itemID),
      let attempt = item.attempt,
      attempt.id == job.attemptID
    else {
      return
    }

    switch phase {
    case .rendering:
      guard case .active(.waitingForRenderSlot) = attempt.state else {
        return
      }
      renderProgressByAttemptID[job.attemptID] = 0
      item.markRendering(
        attemptID: job.attemptID,
        path: path,
        fraction: 0
      )
      updateWaitingSystemProgress()
    case .savingToPhotos:
      renderProgressByAttemptID[job.attemptID] = 1
      item.markSavingToPhotos(
        attemptID: job.attemptID,
        path: path
      )
      releaseScheduledAttempt(job.attemptID)
    }
  }

  private func updateRendering(
    job: VideoExportJob,
    path: VideoExportExecutionPath,
    fraction: Double
  ) {
    guard
      session?.id == job.sessionID,
      let item = session?.item(id: job.itemID),
      let attempt = item.attempt,
      attempt.id == job.attemptID,
      case .active(.rendering) = attempt.state
    else {
      return
    }
    let fraction = min(max(fraction, 0), 1)
    renderProgressByAttemptID[job.attemptID] = max(
      renderProgressByAttemptID[job.attemptID] ?? 0,
      fraction
    )
    item.markRendering(
      attemptID: job.attemptID,
      path: path,
      fraction: fraction
    )
    updateWaitingSystemProgress()
  }

  private func releaseScheduledAttempt(_ attemptID: UUID) {
    guard scheduledAttemptIDs.remove(attemptID) != nil else { return }
    renderProgressByAttemptID[attemptID] = 1
    scheduleWaitingAttempts()
  }

  /// Reports the real predecessor work that must advance before each queued
  /// video can enter the app's render scheduler.
  private func updateWaitingSystemProgress() {
    for (attemptID, dependency) in admissionDependenciesByAttemptID {
      guard
        let relay = systemRelaysByAttemptID[attemptID],
        let job = jobsByAttemptID[attemptID],
        let item = session?.item(id: job.itemID),
        let attempt = item.attempt,
        attempt.id == attemptID,
        case .active(.waitingForRenderSlot) = attempt.state,
        let dependencySnapshot = dependency.snapshot(
          progressByAttemptID: renderProgressByAttemptID
        )
      else {
        continue
      }

      relay.updateWaitingProgress(
        predecessorFraction: dependencySnapshot.fraction,
        videosAhead: dependencySnapshot.videosAhead
      )
    }
  }

  private func handleSystemCancellation(
    sessionID: UUID,
    itemID: VideoClip.ID,
    attemptID: UUID
  ) {
    guard
      let session,
      session.id == sessionID,
      let item = session.item(id: itemID),
      let attempt = item.attempt,
      attempt.id == attemptID,
      item.isTerminal == false,
      let control = controlsByAttemptID[attemptID]
    else {
      return
    }

    item.markCancelling(attemptID: attemptID, origin: .system)
    leaseJobsByAttemptID[attemptID]?.cancel()
    guard control.hasAttachedTask == false else { return }

    finishCancelled(
      sessionID: sessionID,
      itemID: itemID,
      attemptID: attemptID,
      path: control.executionPath,
      origin: .system
    )
  }

  private func finishExported(
    job: VideoExportJob,
    path: VideoExportExecutionPath,
    photos: VideoExportItemModel.Attempt.PhotosState
  ) -> Bool {
    guard
      let session,
      session.id == job.sessionID,
      let item = session.item(id: job.itemID)
    else {
      Self.removeFile(job.outputURL)
      clearAttempt(job.attemptID)
      return false
    }
    let didFinish = item.finish(
      attemptID: job.attemptID,
      with: .exported(
        path: path,
        url: job.outputURL,
        photos: photos
      )
    )
    if didFinish {
      session.markAttemptFinished(itemID: job.itemID)
    } else {
      Self.removeFile(job.outputURL)
    }
    controlsByAttemptID[job.attemptID]?.signalSettled(success: didFinish)
    clearAttempt(job.attemptID)
    return didFinish
  }

  private func finishFailed(
    job: VideoExportJob,
    path: VideoExportExecutionPath?,
    message: String
  ) {
    guard
      let session,
      session.id == job.sessionID,
      let item = session.item(id: job.itemID)
    else {
      clearAttempt(job.attemptID)
      return
    }
    let didFinish = item.finish(
      attemptID: job.attemptID,
      with: .failed(path: path, message: message)
    )
    if didFinish {
      session.markAttemptFinished(itemID: job.itemID)
    }
    controlsByAttemptID[job.attemptID]?.signalSettled(success: false)
    clearAttempt(job.attemptID)
  }

  private func finishCancelled(
    sessionID: UUID,
    itemID: VideoClip.ID,
    attemptID: UUID,
    path: VideoExportExecutionPath?,
    origin: VideoExportCancellationOrigin
  ) {
    Self.removeFile(
      jobsByAttemptID[attemptID]?.outputURL
    )
    guard
      let session,
      session.id == sessionID,
      let item = session.item(id: itemID)
    else {
      clearAttempt(attemptID)
      return
    }
    let didFinish = item.finish(
      attemptID: attemptID,
      with: .cancelled(path: path, origin: origin)
    )
    if didFinish {
      session.markAttemptFinished(itemID: itemID)
    }
    controlsByAttemptID[attemptID]?.signalSettled(success: false)
    clearAttempt(attemptID)
  }

  private func clearAttempt(_ attemptID: UUID) {
    systemRelaysByAttemptID[attemptID]?.seal()
    // App-owned work can settle before the system ever launches its request.
    // A still-queued request must be withdrawn; a launched one ends when its
    // lease-holding operation observes the settlement.
    if let leaseJob = leaseJobsByAttemptID[attemptID],
      case .pending = leaseJob.state
    {
      leaseJob.cancel()
    }
    leaseJobsByAttemptID.removeValue(forKey: attemptID)
    renderProgressByAttemptID[attemptID] = 1
    pendingAttemptIDs.removeAll { $0 == attemptID }
    scheduledAttemptIDs.remove(attemptID)
    unsettledAttemptOrder.removeAll { $0 == attemptID }
    admissionDependenciesByAttemptID.removeValue(forKey: attemptID)
    systemRelaysByAttemptID.removeValue(forKey: attemptID)
    jobsByAttemptID.removeValue(forKey: attemptID)
    controlsByAttemptID.removeValue(forKey: attemptID)
    scheduleWaitingAttempts()
  }

  // MARK: - Output storage

  private func makeOutputURL(
    position: Int,
    attemptID: UUID
  ) -> URL {
    try? FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    return directory.appendingPathComponent(
      "Färg-\(position)-\(attemptID.uuidString).mov"
    )
  }

  /// Only this container's dismissed sessions can have files here.
  private func cleanupExportsDirectory() {
    guard
      let files = try? FileManager.default.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: nil
      )
    else {
      return
    }
    for file in files {
      try? FileManager.default.removeItem(at: file)
    }
  }

  private nonisolated static func removeFile(_ url: URL?) {
    guard let url else { return }
    try? FileManager.default.removeItem(at: url)
  }
}

/// Immutable input for one video export attempt.
/// The lease operation's failure marker; the attempt's real outcome lives in
/// the session model, this only reports the launch as unsuccessful.
private struct ExportLeaseEndedUnsuccessfully: Error {}

/// Immutable input for one video export attempt.
nonisolated struct VideoExportJob: Sendable {
  let sessionID: UUID
  let itemID: VideoClip.ID
  let attemptID: UUID
  let position: Int
  let displayName: String
  let source: VideoSource
  let colorInfo: VideoColorInfo
  let recipe: FargVideoRenderRecipe
  let outputURL: URL
}

/// Runs exactly one video through encoding and automatic Photos import.
///
/// The render permit is released before Photos work begins, allowing a future
/// policy with multiple jobs to overlap lightweight import with the next
/// resource-heavy encode.
nonisolated struct VideoExportJobRunner: Sendable {

  /// Result of an admitted render and its subsequent Photos import.
  struct Outcome: Sendable {
    let path: VideoExportExecutionPath
    let photos: VideoExportItemModel.Attempt.PhotosState
  }

  enum Phase: Sendable {
    case rendering
    case savingToPhotos
  }

  typealias PhotoSaver = @Sendable (URL) async throws -> Void

  let exporter: any VideoExporting
  let renderGate: VideoRenderResourceGate
  let saveToPhotos: PhotoSaver

  func run(
    job: VideoExportJob,
    onRenderAdmission:
      @escaping @Sendable () async throws -> VideoExportExecutionPath,
    onPhase:
      @escaping @Sendable (Phase, VideoExportExecutionPath) async -> Void,
    onRenderProgress:
      @escaping @Sendable (VideoExportExecutionPath, Double) -> Void
  ) async throws -> Outcome {
    let path = try await renderGate.withPermit {
      try Task.checkCancellation()
      let path = try await onRenderAdmission()
      try Task.checkCancellation()
      await onPhase(.rendering, path)
      try Task.checkCancellation()
      try await exporter.export(
        asset: job.source.asset,
        recipe: job.recipe,
        colorInfo: job.colorInfo,
        to: job.outputURL,
        onProgress: { fraction in
          onRenderProgress(path, fraction)
        }
      )
      return path
    }

    try Task.checkCancellation()
    await onPhase(.savingToPhotos, path)
    try Task.checkCancellation()

    do {
      try await saveToPhotos(job.outputURL)
      try Task.checkCancellation()
      return Outcome(path: path, photos: .saved)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      try Task.checkCancellation()
      return Outcome(
        path: path,
        photos: .readyToSave(message: error.localizedDescription)
      )
    }
  }
}

/// Sticky cancellation shared by app controls and a system expiration handler.
///
/// Expiration can race task creation. `attach(_:)` observes an earlier request
/// and immediately cancels the newly-created work, so no attempt escapes its
/// system lease.
nonisolated final class ExportAttemptControl: @unchecked Sendable {

  private let lock = NSLock()
  private var task: Task<Void, Never>?
  private var cancellationDrain: Task<Void, Never>?
  private var origin: VideoExportCancellationOrigin?
  private var path: VideoExportExecutionPath?
  private var didResolveCompletion = false
  private var settleResult: Bool?
  private var settleWaiter: CheckedContinuation<Bool, Never>?
  private var settleWaiterCancelled = false

  var hasAttachedTask: Bool {
    lock.withLock { task != nil }
  }

  var cancellationOrigin: VideoExportCancellationOrigin? {
    lock.withLock { origin }
  }

  var isCancellationRequested: Bool {
    lock.withLock { origin != nil }
  }

  var executionPath: VideoExportExecutionPath? {
    lock.withLock { path }
  }

  func setExecutionPath(_ newPath: VideoExportExecutionPath) {
    lock.withLock {
      if path == nil {
        path = newPath
      }
    }
  }

  func attach(_ newTask: Task<Void, Never>) {
    lock.withLock {
      task = newTask
      if origin != nil, cancellationDrain == nil {
        cancellationDrain = Self.makeCancellationDrain(for: newTask)
      }
    }
  }

  @discardableResult
  func requestCancellation(
    origin newOrigin: VideoExportCancellationOrigin
  ) -> Bool {
    lock.withLock {
      guard didResolveCompletion == false, origin == nil else {
        return false
      }
      origin = newOrigin
      if let task, cancellationDrain == nil {
        cancellationDrain = Self.makeCancellationDrain(for: task)
      }
      return true
    }
  }

  /// Atomically decides whether cancellation or ordinary completion won.
  func resolveCompletion(
    defaultCancellationOrigin: VideoExportCancellationOrigin? = nil
  ) -> VideoExportCancellationOrigin? {
    lock.withLock {
      if origin == nil {
        origin = defaultCancellationOrigin
      }
      didResolveCompletion = true
      return origin
    }
  }

  func wait() async {
    let current = lock.withLock { cancellationDrain ?? task }
    await current?.value
  }

  /// Resolves when the attempt settles, returning whether it exported
  /// successfully. Cancellation wakes a suspended waiter as unsuccessful so a
  /// cancelled lease operation cannot hang inside the continuation. A task
  /// already cancelled when it arrives still resolves: its handler may run
  /// before the continuation is stored.
  func waitForSettlement() async -> Bool {
    await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        lock.withLock {
          if let settleResult {
            continuation.resume(returning: settleResult)
          } else if settleWaiterCancelled {
            continuation.resume(returning: false)
          } else {
            settleWaiter = continuation
          }
        }
      }
    } onCancel: {
      lock.withLock {
        if let settleWaiter {
          settleWaiter.resume(returning: false)
          self.settleWaiter = nil
        } else {
          settleWaiterCancelled = true
        }
      }
    }
  }

  /// Records the attempt's outcome; a suspended or later waiter resolves with it.
  func signalSettled(success: Bool) {
    lock.withLock {
      guard settleResult == nil else { return }
      settleResult = success
      settleWaiter?.resume(returning: success)
      settleWaiter = nil
    }
  }

  /// Runs synchronous media cancellation away from MainActor, then waits for
  /// both its cancellation handler and the worker to release their resources.
  private static func makeCancellationDrain(
    for task: Task<Void, Never>
  ) -> Task<Void, Never> {
    Task.detached(priority: .userInitiated) {
      task.cancel()
      await task.value
    }
  }
}

/// Coalesces sample callbacks to whole-percent app UI updates while keeping
/// scheduler-visible background progress fine-grained.
private nonisolated final class ItemProgressEmitter: @unchecked Sendable {

  private let lock = NSLock()
  private let systemRelay: ContinuedProcessingTaskRelay
  private let onVisibleProgress: @Sendable (VideoExportExecutionPath, Double) -> Void
  private var lastVisiblePercent = -1

  init(
    systemRelay: ContinuedProcessingTaskRelay,
    onVisibleProgress:
      @escaping @Sendable (VideoExportExecutionPath, Double) -> Void
  ) {
    self.systemRelay = systemRelay
    self.onVisibleProgress = onVisibleProgress
  }

  func update(
    path: VideoExportExecutionPath,
    renderFraction: Double
  ) {
    let fraction = min(max(renderFraction, 0), 1)
    systemRelay.updateRenderingProgress(fraction)
    let percent = Int(fraction * 100)

    let shouldEmit = lock.withLock {
      guard percent > lastVisiblePercent else { return false }
      lastVisiblePercent = percent
      return true
    }
    if shouldEmit {
      onVisibleProgress(path, fraction)
    }
  }

  func markSavingToPhotos() {
    systemRelay.markSavingToPhotos()
  }

  func complete() {
    systemRelay.markWorkCompleted()
  }
}

/// Immutable progress and copy shown by one continued-processing task.
nonisolated struct ContinuedProcessingTaskProgressSnapshot:
  Equatable, Sendable
{

  let fraction: Double
  let title: String
  let subtitle: String
}

/// Bridges independently-started app work to the lease-holding job's
/// presentation.
///
/// It caches the latest presentation, mirrors each update onto the job's
/// title/subtitle before launch, and into the launched task's progress
/// channel once `attach(_:)` binds its context.
///
/// The first 5% describes real scheduler admission: predecessor renders must
/// advance before a queued item can start. Its own render occupies 5–99%, and
/// Photos import occupies the final 1%.
nonisolated final class ContinuedProcessingTaskRelay:
  @unchecked Sendable
{

  private static let renderStartFraction = 0.05
  private static let photosStartFraction = 0.99
  private static let progressUnitCount: Int64 = 10_000

  private let lock = NSLock()
  private let displayName: String
  private var job: ContinuedTaskManager.Job<Bool>?
  private var context: ContinuedTaskManager.Context?
  private var latestSnapshot: ContinuedProcessingTaskProgressSnapshot
  private var renderBaseFraction: Double?
  private var didComplete = false

  init(
    displayName: String,
    waitingVideosAhead: Int
  ) {
    self.displayName = displayName
    latestSnapshot = Self.waitingSnapshot(
      displayName: displayName,
      fraction: 0,
      videosAhead: waitingVideosAhead
    )
  }

  /// The lease job, known once submission resolves; later title updates reach
  /// it even before the system launches the request.
  func attachJob(_ job: ContinuedTaskManager.Job<Bool>) {
    lock.withLock { self.job = job }
  }

  /// The launched task's reporting channel, bound when the lease job's
  /// operation starts.
  func attach(_ context: ContinuedTaskManager.Context) {
    context.progress.totalUnitCount = Self.progressUnitCount
    let snapshot = lock.withLock {
      self.context = context
      return latestSnapshot
    }
    dispatch(snapshot)
  }

  /// No further presentation updates leave the relay after settlement.
  func seal() {
    lock.withLock { didComplete = true }
  }

  /// Supplies truthful waiting copy before a system handler is attached.
  func currentSnapshot() -> ContinuedProcessingTaskProgressSnapshot {
    lock.withLock { latestSnapshot }
  }

  /// Advances only while actual predecessor renders make progress.
  func updateWaitingProgress(
    predecessorFraction: Double,
    videosAhead: Int
  ) {
    let queueFraction =
      min(max(predecessorFraction, 0), 1)
      * Self.renderStartFraction
    updateWhileActive { current in
      guard renderBaseFraction == nil else { return nil }
      return Self.waitingSnapshot(
        displayName: displayName,
        fraction: max(current.fraction, queueFraction),
        videosAhead: videosAhead
      )
    }
  }

  /// Marks the app scheduler's real admission point for this render.
  func beginRendering() {
    updateWhileActive { current in
      guard renderBaseFraction == nil else { return nil }
      let base = max(current.fraction, Self.renderStartFraction)
      renderBaseFraction = base
      return Self.renderingSnapshot(
        displayName: displayName,
        fraction: base,
        renderFraction: 0
      )
    }
  }

  func updateRenderingProgress(_ renderFraction: Double) {
    let renderFraction = min(max(renderFraction, 0), 1)
    updateWhileActive { current in
      let base =
        renderBaseFraction
        ?? max(current.fraction, Self.renderStartFraction)
      renderBaseFraction = base
      let overallFraction =
        base
        + renderFraction * (Self.photosStartFraction - base)
      return Self.renderingSnapshot(
        displayName: displayName,
        fraction: max(current.fraction, overallFraction),
        renderFraction: renderFraction
      )
    }
  }

  func markSavingToPhotos() {
    updateWhileActive { current in
      ContinuedProcessingTaskProgressSnapshot(
        fraction: max(current.fraction, Self.photosStartFraction),
        title: Self.exportingTitle(displayName: displayName),
        subtitle: String(localized: "Saving to Photos…")
      )
    }
  }

  func markWorkCompleted() {
    updateWhileActive { _ in
      Self.completedSnapshot(displayName: displayName)
    }
  }

  private func updateWhileActive(
    _ transform:
      (
        ContinuedProcessingTaskProgressSnapshot
      ) -> ContinuedProcessingTaskProgressSnapshot?
  ) {
    let update: ContinuedProcessingTaskProgressSnapshot? = lock.withLock {
      guard
        didComplete == false,
        let next = transform(latestSnapshot),
        next.fraction >= latestSnapshot.fraction,
        next != latestSnapshot
      else {
        return nil
      }
      latestSnapshot = next
      return next
    }
    if let update {
      dispatch(update)
    }
  }

  private func dispatch(
    _ snapshot: ContinuedProcessingTaskProgressSnapshot
  ) {
    let (context, job) = lock.withLock { (self.context, self.job) }
    Task {
      // Progress flows into the launched task through the operation's context;
      // titles also update the job itself so queued requests stay current.
      context?.progress.completedUnitCount = Int64(
        snapshot.fraction * Double(Self.progressUnitCount)
      )
      await job?.updateTitle(
        snapshot.title,
        subtitle: snapshot.subtitle
      )
    }
  }

  private static func waitingSnapshot(
    displayName: String,
    fraction: Double,
    videosAhead: Int
  ) -> ContinuedProcessingTaskProgressSnapshot {
    let subtitle: String
    switch videosAhead {
    case ...0:
      subtitle = String(localized: "Waiting for render slot…")
    case 1:
      subtitle = String(localized: "Waiting for 1 earlier video…")
    default:
      subtitle = String(
        localized: "Waiting for \(videosAhead) earlier videos…",
        comment:
          "Queued export subtitle. The variable is the count of earlier videos."
      )
    }
    return ContinuedProcessingTaskProgressSnapshot(
      fraction: min(max(fraction, 0), Self.renderStartFraction),
      title: String(
        localized: "Waiting to export \(displayName)",
        comment:
          "System queued-export title. The variable is the video's display name."
      ),
      subtitle: subtitle
    )
  }

  private static func renderingSnapshot(
    displayName: String,
    fraction: Double,
    renderFraction: Double
  ) -> ContinuedProcessingTaskProgressSnapshot {
    let percent = Int(min(max(renderFraction, 0), 1) * 100)
    return ContinuedProcessingTaskProgressSnapshot(
      fraction: min(max(fraction, 0), Self.photosStartFraction),
      title: exportingTitle(displayName: displayName),
      subtitle: String(
        localized: "\(percent)% complete",
        comment:
          "System export progress subtitle. The variable is the render's whole-number percentage."
      )
    )
  }

  private static func completedSnapshot(
    displayName: String
  ) -> ContinuedProcessingTaskProgressSnapshot {
    ContinuedProcessingTaskProgressSnapshot(
      fraction: 1,
      title: exportingTitle(displayName: displayName),
      subtitle: String(localized: "Complete")
    )
  }

  private static func exportingTitle(displayName: String) -> String {
    String(
      localized: "Exporting \(displayName)",
      comment:
        "System export progress title. The variable is the video's display name."
    )
  }
}
