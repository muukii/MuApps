import CloudKitData
import CloudKitDataStack
import Foundation
import SwiftData

@MainActor
final class VerseMediaStore {

  let rootURL: URL
  private weak var store: CloudDataStore?

  init(rootURL: URL) {
    self.rootURL = rootURL
  }

  func connect(store: CloudDataStore) {
    self.store = store
  }

  var assetStore: CloudDataAssetStore {
    CloudDataAssetStore(
      materializeOutgoing: { [self] reference, destination in
        try await materialize(reference, at: destination)
      },
      installIncoming: { [self] reference, action in
        try await install(reference, action: action)
      }
    )
  }

  func fileURL(for identifier: String) throws -> URL {
    let components = identifier.split(separator: "/", omittingEmptySubsequences: false)
    guard components.count == 2, UUID(uuidString: String(components[0])) != nil,
      components[1].hasPrefix("original."),
      components[1].dropFirst("original.".count).allSatisfy({
        $0.isASCII && ($0.isLetter || $0.isNumber)
      }),
      components[1].count <= 32
    else {
      throw VerseLibraryError.invalidAsset
    }
    return rootURL.appendingPathComponent(identifier)
  }

  func importOriginal(from source: URL, for item: VideoItem) async throws -> URL {
    let destination = try fileURL(for: item.originalAsset.localIdentifier)
    try await Task.detached(priority: .userInitiated) {
      try Self.copyAtomically(from: source, to: destination)
    }.value
    return destination
  }

  private func materialize(_ reference: CloudDataAssetReference, at destination: URL) async throws {
    guard let store, let id = UUID(uuidString: reference.recordName) else {
      throw VerseLibraryError.invalidAsset
    }
    switch (reference.recordType, reference.fieldKey) {
    case ("VerseTranscript", "document"):
      let descriptor = FetchDescriptor<TranscriptDocument>(predicate: #Predicate { $0.id == id })
      guard let data = try store.modelContainer.mainContext.fetch(descriptor).first?.contents else {
        throw VerseLibraryError.itemNotFound
      }
      try data.write(to: destination, options: .atomic)
    case ("VerseVideo", "original"):
      let source = try fileURL(for: reference.localIdentifier)
      try await Task.detached {
        try FileManager.default.copyItem(at: source, to: destination)
      }.value
    default:
      throw VerseLibraryError.invalidAsset
    }
  }

  func install(_ reference: CloudDataAssetReference, action: CloudDataIncomingAssetAction)
    async throws
  {
    guard let store, let id = UUID(uuidString: reference.recordName) else {
      throw VerseLibraryError.invalidAsset
    }
    switch (reference.recordType, reference.fieldKey) {
    case ("VerseTranscript", "document"):
      let contents: Data?
      switch action {
      case .replace(let source):
        let data = try Data(contentsOf: source)
        _ = try JSONDecoder().decode(Subtitle.self, from: data)
        contents = data
      case .remove:
        contents = nil
      }
      try store.transaction { transaction in
        let descriptor = FetchDescriptor<TranscriptDocument>(predicate: #Predicate { $0.id == id })
        guard let document = try transaction.modelContext.fetch(descriptor).first else {
          return
        }
        document.contents = contents
      }
    case ("VerseVideo", "original"):
      let descriptor = FetchDescriptor<VideoItem>(predicate: #Predicate { $0.id == id })
      let item = try store.modelContainer.mainContext.fetch(descriptor).first
      let destination = try fileURL(for: reference.localIdentifier)
      switch action {
      case .replace(let source):
        guard item?.source == .importedFile else {
          return
        }
        try await Task.detached {
          try Self.copyAtomically(from: source, to: destination)
        }.value
      case .remove:
        if FileManager.default.fileExists(atPath: destination.path) {
          try FileManager.default.removeItem(at: destination)
        }
      }
      try store.transaction { transaction in
        let descriptor = FetchDescriptor<VideoItem>(predicate: #Predicate { $0.id == id })
        guard let item = try transaction.modelContext.fetch(descriptor).first,
          item.source == .importedFile
        else { return }
        switch action {
        case .replace: item.downloadedFileURL = destination
        case .remove: item.downloadedFileName = nil
        }
      }
    default:
      throw VerseLibraryError.invalidAsset
    }
  }

  private nonisolated static func copyAtomically(from source: URL, to destination: URL) throws {
    let manager = FileManager.default
    try manager.createDirectory(
      at: destination.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    let temporary = destination.deletingLastPathComponent().appendingPathComponent(
      UUID().uuidString
    )
    defer { try? manager.removeItem(at: temporary) }
    try manager.copyItem(at: source, to: temporary)
    if manager.fileExists(atPath: destination.path) {
      _ = try manager.replaceItemAt(destination, withItemAt: temporary)
    } else {
      try manager.moveItem(at: temporary, to: destination)
    }
  }

}
