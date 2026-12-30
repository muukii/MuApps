import CloudKitDataStack
import Foundation
import Observation
import SwiftData

@MainActor
@Observable
public final class VerseLibraryRuntime {

  public static let containerIdentifier = "iCloud.app.muukii.verse"
  public static let storeID = CloudDataStoreID(rawValue: "verse-library-v1")

  private let stack: CloudKitDataStack
  public let content: VerseContentStore
  public let sessions: TranscriptionSessionService
  let media: VerseMediaStore
  public private(set) var lastRefreshError: String?
  @ObservationIgnored private var refreshTask: Task<Void, Never>?
  private var isClosed = false

  public var modelContainer: ModelContainer {
    content.store.modelContainer
  }
  public var observation: CloudDataSyncObservation {
    stack.observation
  }

  public init(rootURL: URL, inMemory: Bool = false, syncEnabled: Bool = true) throws {
    try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
    let media = VerseMediaStore(rootURL: rootURL.appendingPathComponent("Media", isDirectory: true))
    self.media = media
    let location: CloudDataStoreLocation =
      if inMemory {
        .inMemory
      } else {
        .file(rootURL.appendingPathComponent("Library.store"))
      }
    let transport: CloudDataTransportConfiguration =
      if syncEnabled {
        .cloudKit(
          containerIdentifier: Self.containerIdentifier,
          databaseScopes: [.private],
          subscriptionIDs: [.private: .init(rawValue: "verse-library-private-v1")]
        )
      } else {
        .offline
      }
    let stack = try CloudKitDataStack(
      schema: VerseDataSchema.make(),
      stores: CloudDataStoreDirectory(
        knownStores: [
          CloudDataStoreConfiguration(
            id: Self.storeID,
            location: location,
            remoteZone: CloudDataRemoteZone(
              databaseScope: .private,
              zoneID: CloudDataZoneID(zoneName: "VerseLibrary-v1")
            )
          )
        ],
        engineStateDirectoryURL: rootURL.appendingPathComponent("Sync", isDirectory: true)
      ),
      transport: transport,
      assetStore: media.assetStore
    )
    self.stack = stack
    guard let store = stack.store(for: Self.storeID) else {
      throw VerseLibraryError.storeUnavailable
    }
    media.connect(store: store)
    self.content = VerseContentStore(store: store, media: media)
    self.sessions = TranscriptionSessionService(store: store)
  }

  /// CKSyncEngine can replace individual save errors with a generic batch failure.
  public func pendingFailureDetails() throws -> [String] {
    Self.failureDetails(for: try content.store.pendingMutations())
  }

  static func failureDetails(for mutations: [CloudDataPendingMutationSnapshot]) -> [String] {
    let failures = mutations.compactMap { mutation -> String? in
      guard let message = mutation.latestErrorMessage else { return nil }
      let category = mutation.latestErrorCategory?.rawValue ?? "unknown"
      return "\(mutation.recordType) · \(mutation.kind.rawValue) · \(category) — \(message)"
    }
    return Set(failures).sorted()
  }

  public func refresh() async {
    guard !isClosed else { return }
    if let refreshTask {
      await refreshTask.value
      return
    }
    let task = Task { await self.refreshStack() }
    refreshTask = task
    await task.value
    refreshTask = nil
  }

  public func shutdown() async {
    isClosed = true
    refreshTask?.cancel()
    await refreshTask?.value
  }

  private func refreshStack() async {
    await stack.start()
    do {
      try Task.checkCancellation()
      try await stack.fetchChanges()
      try Task.checkCancellation()
      try await stack.sendChanges()
      lastRefreshError = nil
    } catch {
      lastRefreshError = error.localizedDescription
    }
  }

  public func keepLibraryAndResumeAfterAccountChange() async throws {
    guard !isClosed else { throw CancellationError() }
    try await stack.resumeTransportAfterAccountChange()
    await refresh()
  }

}

public enum VerseLibraryError: LocalizedError {
  case storeUnavailable
  case itemNotFound
  case invalidAsset

  public var errorDescription: String? {
    switch self {
    case .storeUnavailable: "The Verse library could not be opened. No data was deleted."
    case .itemNotFound: "This content is no longer in the library."
    case .invalidAsset: "The library received an invalid media resource."
    }
  }
}
