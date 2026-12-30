import VerseLibrary
//
//  DownloadManager.swift
//  YouTubeSubtitle
//
//  Created by Hiroshi Kimura on 2025/12/05.
//

import ContinuedTaskManager
import Foundation
import SwiftData
import TypedIdentifier
import YouTubeKit

// MARK: - Download State (for UI)

/// UI state representation for downloads.
/// Note: This is different from DownloadStateEntity.Status which is for persistence.
enum DownloadState: String, Sendable {
  case pending
  case downloading
  case downloadingAudio
  case assembling
  case completed
  case failed
  case cancelled
}

// MARK: - Download Progress

struct DownloadProgress: Sendable {
  let itemID: TypedIdentifier<VideoItem>
  let videoID: YouTubeContentID
  let videoTitle: String?
  var fractionCompleted: Double
  var state: DownloadState
  var errorMessage: String? = nil
}

// MARK: - Download Error

enum DownloadError: LocalizedError {
  case invalidURL
  case alreadyQueued
  case qualityUnavailable
  case taskExpired
  case noData
  case fileWriteFailed(any Error)
  case cancelled
  case videoItemNotFound
  case downloadStateNotFound
  /// The server answered with a non-success status; the body is not media.
  case httpStatus(Int)

  var errorDescription: String? {
    switch self {
    case .alreadyQueued:
      return "This video already has a download in progress or a saved file."
    case .qualityUnavailable:
      return "The selected quality is no longer available. Reopen Download to choose another quality."
    case .invalidURL:
      return "Invalid download URL"
    case .taskExpired:
      return "Download was interrupted by the system"
    case .noData:
      return "No data received"
    case .fileWriteFailed(let error):
      return "Failed to save file: \(error.localizedDescription)"
    case .cancelled:
      return "Download was cancelled"
    case .videoItemNotFound:
      return "Video item not found"
    case .downloadStateNotFound:
      return "Download state not found"
    case .httpStatus(let statusCode):
      return "The server refused the download (HTTP \(statusCode))"
    }
  }
}

// MARK: - Download Session Delegate

/// Handles URLSessionDownloadTask delegate callbacks and bridges to async/await.
private final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {

  struct ProgressUpdate: Sendable {
    let bytesWritten: Int64
    let totalBytesWritten: Int64
    let totalBytesExpectedToWrite: Int64

    var fractionCompleted: Double {
      guard totalBytesExpectedToWrite > 0 else { return 0 }
      return Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
    }
  }

  enum DownloadEvent: Sendable {
    case progress(ProgressUpdate)
    case completed(URL)
    case failed(any Error)
  }

  private let continuation: AsyncStream<DownloadEvent>.Continuation
  private let destinationURL: URL

  init(continuation: AsyncStream<DownloadEvent>.Continuation, destinationURL: URL) {
    self.continuation = continuation
    self.destinationURL = destinationURL
    super.init()
  }

  func urlSession(
    _ session: URLSession,
    downloadTask: URLSessionDownloadTask,
    didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64,
    totalBytesExpectedToWrite: Int64
  ) {
    let update = ProgressUpdate(
      bytesWritten: bytesWritten,
      totalBytesWritten: totalBytesWritten,
      totalBytesExpectedToWrite: totalBytesExpectedToWrite
    )
    continuation.yield(.progress(update))
  }

  func urlSession(
    _ session: URLSession,
    downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    // A refused request still "finishes" with an error page as the body, which
    // would otherwise be saved as media and fail much later when decoded.
    if let response = downloadTask.response as? HTTPURLResponse,
      !(200..<300).contains(response.statusCode)
    {
      continuation.yield(.failed(DownloadError.httpStatus(response.statusCode)))
      return
    }

    // IMPORTANT: Must move file immediately - temp file is deleted when this method returns
    do {
      // Remove existing file if any
      try? FileManager.default.removeItem(at: destinationURL)
      try FileManager.default.moveItem(at: location, to: destinationURL)
      continuation.yield(.completed(destinationURL))
    } catch {
      continuation.yield(.failed(DownloadError.fileWriteFailed(error)))
    }
  }

  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    didCompleteWithError error: (any Error)?
  ) {
    if let error {
      continuation.yield(.failed(error))
    }
    continuation.finish()
  }
}

// MARK: - Download Manager

/// Manages video downloads through ContinuedTaskManager, which requests
/// continued background execution on iOS and falls back to ordinary
/// execution elsewhere. Progress is automatically displayed in Live Activity.
@Observable
@MainActor
final class DownloadManager: Sendable {

  // MARK: - Observable State

  /// Active downloads with their progress (for UI observation)
  private(set) var activeDownloads: [TypedIdentifier<VideoItem>: DownloadProgress] = [:]

  /// Pending downloads in queue
  private(set) var pendingItemIDs: [TypedIdentifier<VideoItem>] = []

  // MARK: - Private Properties

  /// Permitted wildcard prefix declared in Verse's Info.plist.
  private let continuedTasks = ContinuedTaskManager(
    identifierPrefix: "app.muukii.verse.download"
  )
  private let modelContainer: ModelContainer
  let directory: URL
  private var isClosed = false
  private var submissions: [UUID: Task<Void, Never>] = [:]
  private var temporaryDownloads: [UUID: Task<URL, any Error>] = [:]
  private var jobs: [TypedIdentifier<VideoItem>: ContinuedTaskManager.Job<Bool>] = [:]
  private var urlSessionTasks: [TypedIdentifier<VideoItem>: URLSessionDownloadTask] = [:]
  #if !os(iOS)
  /// Continued tasks are unsupported here, so foreground downloads keep
  /// the former one-at-a-time admission.
  private let serialGate = SerialDownloadGate()
  #endif

  // MARK: - Initialization

  init(
    modelContainer: ModelContainer,
    directory: URL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  ) {
    self.modelContainer = modelContainer
    self.directory = directory
  }

  func shutdown() async {
    isClosed = true
    let transfers = temporaryDownloads.values
    for transfer in transfers { transfer.cancel() }
    // Submission hops to the manager actor before it returns a job handle.
    for submission in submissions.values { await submission.value }
    let pending = jobs.values
    await continuedTasks.cancelAll()
    for job in pending { _ = try? await job.value }
    for transfer in transfers { _ = await transfer.result }
    jobs.removeAll()
    pendingItemIDs.removeAll()
    activeDownloads.removeAll()
  }

  // MARK: - Public API

  /// Queue a new download for the specified video and stream.
  /// Returns the VideoItem ID for tracking.
  @discardableResult
  func queueDownload(
    videoID: YouTubeContentID,
    option: YouTubeStreamService.DownloadOption
  ) async throws -> TypedIdentifier<VideoItem> {

    guard !isClosed else { throw CancellationError() }
    // Fetch VideoItem
    let context = ModelContext(modelContainer)
    let videoIDRaw = videoID.rawValue
    let descriptor = FetchDescriptor<VideoItem>(
      predicate: #Predicate { $0._videoID == videoIDRaw }
    )
    guard let item = try? context.fetch(descriptor).first else {
      throw DownloadError.videoItemNotFound
    }

    guard item.downloadState == nil, !item.isDownloaded, jobs[item.typedID] == nil else {
      throw DownloadError.alreadyQueued
    }

    // Create DownloadStateEntity and attach to VideoItem
    let entity = DownloadStateEntity(
      streamURL: option.video.url.absoluteString,
      fileExtension: option.video.fileExtension.rawValue,
      audioStreamURL: option.audio?.url.absoluteString
    )
    item.downloadState = entity
    context.insert(entity)

    try context.save()

    let itemID = item.typedID

    // Update observable state
    activeDownloads[itemID] = DownloadProgress(
      itemID: itemID,
      videoID: videoID,
      videoTitle: item.title,
      fractionCompleted: 0,
      state: .pending
    )
    pendingItemIDs.append(itemID)

    await submitDownload(itemID: itemID)

    return itemID
  }

  /// Cancel a specific download.
  func cancelDownload(itemID: TypedIdentifier<VideoItem>) {
    if let job = jobs[itemID] {
      // Cancelling flips a pending job to .cancelled before the check, so
      // its pre-cancellation state is captured first.
      let wasPending: Bool
      switch job.state {
      case .pending:
        wasPending = true
      default:
        wasPending = false
      }
      job.cancel()
      urlSessionTasks[itemID]?.cancel()
      // A job cancelled before its operation starts never reaches the
      // operation's cleanup, so its bookkeeping is removed here.
      guard wasPending else { return }
      jobs[itemID] = nil
    }
    deleteDownloadState(itemID: itemID)
    activeDownloads.removeValue(forKey: itemID)
    pendingItemIDs.removeAll { $0 == itemID }
  }

  /// Cancel all downloads for a specific video ID.
  /// Call this when deleting a VideoItem.
  func cancelDownloads(for videoID: YouTubeContentID) {
    let itemsToCancel = activeDownloads.filter { $0.value.videoID == videoID }
    for (itemID, _) in itemsToCancel {
      cancelDownload(itemID: itemID)
    }
  }

  /// Resume a paused download.
  /// - Note: Currently not implemented. Paused downloads need to be restarted.
  func resumeDownload(itemID: TypedIdentifier<VideoItem>) {
    // TODO: Implement resume functionality
    // For now, this is a no-op as the download system doesn't support pause/resume yet
  }

  /// Get download progress for a specific video ID.
  func downloadProgress(for videoID: YouTubeContentID) -> DownloadProgress? {
    activeDownloads.values.first { $0.videoID == videoID }
  }

  // MARK: - Temporary Download (for transcription)

  /// Download a video temporarily for transcription purposes.
  /// - The file is saved to NSTemporaryDirectory()
  /// - No SwiftData persistence (caller is responsible for cleanup)
  /// - Progress is reported via callback
  /// - Parameters:
  ///   - streamURL: URL of the video stream to download
  ///   - videoID: Video ID for filename generation
  ///   - fileExtension: File extension (e.g., "mp4")
  ///   - progressHandler: Callback for progress updates (0.0 to 1.0)
  /// - Returns: URL of the downloaded temporary file
  func downloadTemporary(
    streamURL: URL,
    videoID: YouTubeContentID,
    fileExtension: String,
    progressHandler: @MainActor @escaping (Double) -> Void
  ) async throws -> URL {
    guard !isClosed else { throw CancellationError() }
    let id = UUID()
    let transfer = Task {
      try await self.transferTemporary(
        streamURL: streamURL, videoID: videoID, fileExtension: fileExtension,
        progressHandler: progressHandler
      )
    }
    temporaryDownloads[id] = transfer
    defer { temporaryDownloads[id] = nil }
    return try await withTaskCancellationHandler {
      try await transfer.value
    } onCancel: {
      transfer.cancel()
    }
  }

  private func transferTemporary(
    streamURL: URL,
    videoID: YouTubeContentID,
    fileExtension: String,
    progressHandler: @MainActor @escaping (Double) -> Void
  ) async throws -> URL {
    try Task.checkCancellation()
    let tempDir = FileManager.default.temporaryDirectory
    let fileName = "\(videoID.rawValue)_temp_\(UUID().uuidString).\(fileExtension)"
    let destinationURL = tempDir.appendingPathComponent(fileName)

    // Create AsyncStream for delegate events
    var downloadDelegate: DownloadSessionDelegate?
    let eventStream = AsyncStream<DownloadSessionDelegate.DownloadEvent> { continuation in
      downloadDelegate = DownloadSessionDelegate(
        continuation: continuation,
        destinationURL: destinationURL
      )
    }

    // Create URLSession with delegate
    let session = URLSession(
      configuration: .default,
      delegate: downloadDelegate,
      delegateQueue: nil
    )

    // Start download task
    let downloadTask = session.downloadTask(with: streamURL)
    defer { session.invalidateAndCancel() }
    downloadTask.resume()

    // Track for progress throttling
    var lastProgressUpdate = Date()
    var finalURL: URL?

    // Process events from delegate
    for await event in eventStream {
      try Task.checkCancellation()

      switch event {
      case .progress(let update):
        // Throttle progress updates
        let now = Date()
        if now.timeIntervalSince(lastProgressUpdate) >= 0.3 {
          lastProgressUpdate = now
          progressHandler(update.fractionCompleted)
        }

      case .completed(let movedURL):
        finalURL = movedURL

      case .failed(let error):
        session.invalidateAndCancel()
        throw error
      }
    }

    try Task.checkCancellation()
    guard let resultURL = finalURL else {
      throw DownloadError.noData
    }

    return resultURL
  }

  /// Restore pending downloads on app launch.
  func restorePendingDownloads() async {
    guard !isClosed else { return }

    let context = ModelContext(modelContainer)
    // Find VideoItems that have active download state
    let descriptor = FetchDescriptor<VideoItem>()

    guard let items = try? context.fetch(descriptor) else { return }

    // Filter items with downloadState
    let pendingItems = items.filter { $0.downloadState != nil }

    var restoredIDs: [TypedIdentifier<VideoItem>] = []
    for item in pendingItems {
      guard let downloadState = item.downloadState, activeDownloads[item.typedID] == nil else { continue }

      activeDownloads[item.typedID] = DownloadProgress(
        itemID: item.typedID,
        videoID: item.videoID,
        videoTitle: item.title,
        fractionCompleted: 0,
        state: .pending
      )

      // Transfers and exports are transient; interrupted jobs restart from their source URLs.
      downloadState.status = .pending
      pendingItemIDs.append(item.typedID)
      restoredIDs.append(item.typedID)
    }

    for itemID in restoredIDs {
      await submitDownload(itemID: itemID)
    }
  }

  /// Submits one download as a continued task; rejected requests run ordinarily.
  private func submitDownload(itemID: TypedIdentifier<VideoItem>) async {
    guard !isClosed, pendingItemIDs.contains(itemID), let progress = activeDownloads[itemID] else { return }
    let id = UUID()
    let submission = Task { await self.submit(progress) }
    submissions[id] = submission
    await submission.value
    submissions[id] = nil
  }

  private func submit(_ progress: DownloadProgress) async {
    let itemID = progress.itemID
    let job = await continuedTasks.submit(
      title: progress.videoTitle ?? "Downloading video",
      subtitle: "YouTube: \(progress.videoID)",
      strategy: .queue
    ) { [weak self] context in
      guard let self else {
        throw DownloadError.cancelled
      }
      #if !os(iOS)
      return await self.serialGate.withPermit {
        await self.performDownload(itemID: itemID, context: context)
      }
      #else
      return await self.performDownload(itemID: itemID, context: context)
      #endif
    }
    guard pendingItemIDs.contains(itemID) else {
      job.cancel()
      _ = try? await job.value
      return
    }
    jobs[itemID] = job
  }

  // MARK: - Download Execution

  /// Perform the download inside a continued task's job.
  private func performDownload(
    itemID: TypedIdentifier<VideoItem>,
    context taskContext: ContinuedTaskManager.Context
  ) async -> Bool {
    let context = ModelContext(modelContainer)
    let rawID = itemID.raw
    let descriptor = FetchDescriptor<VideoItem>(predicate: #Predicate { $0.id == rawID })
    let stagingDirectory = FileManager.default.temporaryDirectory
      .appendingPathComponent("VerseDownload-\(UUID().uuidString)", isDirectory: true)
    defer {
      try? FileManager.default.removeItem(at: stagingDirectory)
      urlSessionTasks[itemID] = nil
      jobs[itemID] = nil
      pendingItemIDs.removeAll { $0 == itemID }
    }

    do {
      try Task.checkCancellation()
      guard let item = try context.fetch(descriptor).first else {
        throw DownloadError.videoItemNotFound
      }
      guard let entity = item.downloadState else {
        throw DownloadError.downloadStateNotFound
      }
      guard let videoURL = URL(string: entity.streamURL) else {
        throw DownloadError.invalidURL
      }
      let fileExtension = entity.fileExtension
      let audioStreamURL = entity.audioStreamURL
      let videoID = item.videoID
      entity.status = .downloading
      try context.save()
      try FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)

      let videoFile = try await downloadFile(
        from: videoURL,
        destinationURL: stagingDirectory.appendingPathComponent("video.\(fileExtension)"),
        itemID: itemID,
        context: taskContext,
        state: .downloading
      )

      let completedFile: URL
      if let audioURLString = audioStreamURL {
        guard let audioURL = URL(string: audioURLString) else { throw DownloadError.invalidURL }
        let audioFile = try await downloadFile(
          from: audioURL,
          destinationURL: stagingDirectory.appendingPathComponent("audio.m4a"),
          itemID: itemID,
          context: taskContext,
          state: .downloadingAudio
        )
        updateProgress(itemID: itemID, fraction: 0, state: .assembling)
        await taskContext.updateTitle("Saving video", subtitle: "Preparing MP4...")
        completedFile = stagingDirectory.appendingPathComponent("assembled.mp4")
        try await MP4Assembler.assemble(video: videoFile, audio: audioFile, output: completedFile)
      } else {
        completedFile = videoFile
      }

      try Task.checkCancellation()
      // A remote deletion may arrive while the network task is suspended.
      let publishContext = ModelContext(modelContainer)
      guard let currentItem = try publishContext.fetch(descriptor).first,
        let currentState = currentItem.downloadState
      else { throw DownloadError.videoItemNotFound }
      // Publish only a complete file, with a unique name so a failed run cannot replace saved media.
      guard !isClosed else { throw CancellationError() }
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let destination = directory.appendingPathComponent(
        "\(videoID.rawValue)_\(UUID().uuidString).\(fileExtension)"
      )
      try FileManager.default.moveItem(at: completedFile, to: destination)
      do {
        currentItem.downloadedFileURL = destination
        publishContext.delete(currentState)
        currentItem.downloadState = nil
        try publishContext.save()
      } catch {
        publishContext.rollback()
        try? FileManager.default.removeItem(at: destination)
        throw error
      }
      activeDownloads.removeValue(forKey: itemID)
      return true
    } catch {
      if Task.isCancelled {
        deleteDownloadState(itemID: itemID)
        activeDownloads.removeValue(forKey: itemID)
      } else {
        await markFailed(itemID: itemID, context: context)
        activeDownloads[itemID]?.errorMessage = error.localizedDescription
      }
      return false
    }
  }

  /// Download file using URLSessionDownloadTask (efficient, runs in background).
  private func downloadFile(
    from url: URL,
    destinationURL: URL,
    itemID: TypedIdentifier<VideoItem>,
    context taskContext: ContinuedTaskManager.Context,
    state: DownloadState
  ) async throws -> URL {
    try Task.checkCancellation()
    taskContext.progress.totalUnitCount = 100
    updateProgress(itemID: itemID, fraction: 0, state: state)

    // Create AsyncStream for delegate events
    // Pass destinationURL to delegate so it can move file immediately in callback
    var downloadDelegate: DownloadSessionDelegate?
    let eventStream = AsyncStream<DownloadSessionDelegate.DownloadEvent> { continuation in
      downloadDelegate = DownloadSessionDelegate(
        continuation: continuation,
        destinationURL: destinationURL
      )
    }

    // Create URLSession with delegate
    let session = URLSession(
      configuration: .default,
      delegate: downloadDelegate,
      delegateQueue: nil  // Use system queue for callbacks
    )

    // Start download task
    let downloadTask = session.downloadTask(with: url)
    urlSessionTasks[itemID] = downloadTask
    defer {
      session.invalidateAndCancel()
      urlSessionTasks[itemID] = nil
    }
    downloadTask.resume()

    // Track for progress throttling
    var lastProgressUpdate = Date()
    var finalURL: URL?

    // A stalled transfer must also stop promptly when its owning task is cancelled.
    try await withTaskCancellationHandler {
      for await event in eventStream {
        try Task.checkCancellation()

        switch event {
        case .progress(let update):
          // Throttle progress updates to avoid excessive main thread work
          let now = Date()
          if now.timeIntervalSince(lastProgressUpdate) >= 0.3 {
            lastProgressUpdate = now

            let fraction = update.fractionCompleted

            // Update Live Activity progress
            taskContext.progress.completedUnitCount = Int64(fraction * 100)
            let phaseTitle: String
            switch state {
            case .downloadingAudio:
              phaseTitle = "Downloading audio"
            default:
              phaseTitle = "Downloading video"
            }
            await taskContext.updateTitle(
              phaseTitle,
              subtitle: "\(Int(fraction * 100))%"
            )

            // Update observable state on main thread
            updateProgress(itemID: itemID, fraction: fraction, state: state)
          }

        case .completed(let movedURL):
          // File was already moved to destination in delegate callback
          finalURL = movedURL

        case .failed(let error):
          urlSessionTasks[itemID] = nil
          session.invalidateAndCancel()
          throw error
        }
      }

    } onCancel: {
      downloadTask.cancel()
    }
    try Task.checkCancellation()

    // Clean up
    urlSessionTasks[itemID] = nil
    session.finishTasksAndInvalidate()

    guard let resultURL = finalURL else {
      throw DownloadError.noData
    }

    return resultURL
  }

  // MARK: - Helpers

  private func updateProgress(itemID: TypedIdentifier<VideoItem>, fraction: Double, state: DownloadState) {
    if var progress = activeDownloads[itemID] {
      progress.fractionCompleted = fraction
      progress.state = state
      activeDownloads[itemID] = progress
    }
  }

  private func markFailed(
    itemID: TypedIdentifier<VideoItem>,
    context: ModelContext
  ) async {
    let rawID = itemID.raw
    let descriptor = FetchDescriptor<VideoItem>(
      predicate: #Predicate { $0.id == rawID }
    )
    if let item = try? context.fetch(descriptor).first {
      // Delete DownloadStateEntity (failed)
      if let entity = item.downloadState {
        context.delete(entity)
      }
      item.downloadState = nil
      try? context.save()
    }

    updateProgress(itemID: itemID, fraction: 0, state: .failed)
    pendingItemIDs.removeAll { $0 == itemID }
  }

  private func deleteDownloadState(itemID: TypedIdentifier<VideoItem>) {
    let context = ModelContext(modelContainer)
    let rawID = itemID.raw
    let descriptor = FetchDescriptor<VideoItem>(
      predicate: #Predicate { $0.id == rawID }
    )
    if let item = try? context.fetch(descriptor).first {
      if let entity = item.downloadState {
        context.delete(entity)
      }
      item.downloadState = nil
      try? context.save()
    }
  }
}

#if !os(iOS)
/// Admits one download at a time, preserving FIFO order.
private actor SerialDownloadGate {

  private var held = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func withPermit<T>(_ work: () async -> T) async -> T {
    if held {
      await withCheckedContinuation { waiters.append($0) }
    }
    held = true
    defer { handOff() }
    return await work()
  }

  private func handOff() {
    if let next = waiters.first {
      waiters.removeFirst()
      next.resume()
    } else {
      held = false
    }
  }
}
#endif
