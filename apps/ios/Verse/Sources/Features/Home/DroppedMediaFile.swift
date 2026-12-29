//
//  DroppedMediaFile.swift
//  Verse
//

import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// An audio or video file dropped onto Home, staged as an app-owned copy.
///
/// Unlike `fileImporter`, drag and drop does not hand over a security-scoped
/// URL: CoreTransferable guarantees the received file only inside the import
/// closure, and on iPad it is usually a provider-made copy. Staging the file in
/// a unique temporary directory gives the import a file the app owns, keeping
/// the original file name so the history title and file extension survive.
nonisolated struct DroppedMediaFile: Sendable {

  /// The dropped file's name, used for batch ordering and failure messages.
  let fileName: String

  /// The staged copy, or why staging failed.
  ///
  /// A failure is kept as a value instead of being thrown from the import
  /// closure, so one unreadable file is reported in the import alert rather
  /// than silently dropped — and cannot keep its siblings from importing.
  let stagedFile: Result<URL, any Error>

  /// Removes the staging directory. Call after every import attempt: the
  /// library copies the staged file into its store, so the staged copy is
  /// left behind whether or not the import succeeded.
  func discardStagedFile() {
    guard case .success(let stagedFileURL) = stagedFile else { return }
    try? FileManager.default.removeItem(at: stagedFileURL.deletingLastPathComponent())
  }

  /// Loads and stages one dropped item for drop targets that receive item
  /// providers rather than transferred values.
  static func load(from itemProvider: NSItemProvider) async -> DroppedMediaFile {
    do {
      return try await withCheckedThrowingContinuation { continuation in
        _ = itemProvider.loadTransferable(type: DroppedMediaFile.self) { result in
          continuation.resume(with: result)
        }
      }
    } catch {
      return DroppedMediaFile(
        fileName: itemProvider.suggestedName ?? "Dropped file",
        stagedFile: .failure(error)
      )
    }
  }

  /// Stages a received file while its transient URL is still valid.
  static func stage(_ received: ReceivedTransferredFile) -> DroppedMediaFile {
    let sourceURL = received.file
    // Harmless when the URL carries no security scope.
    let isAccessingSecurityScope = sourceURL.startAccessingSecurityScopedResource()
    defer {
      if isAccessingSecurityScope {
        sourceURL.stopAccessingSecurityScopedResource()
      }
    }

    let fileManager = FileManager.default
    let stagingDirectoryURL = fileManager.temporaryDirectory
      .appending(path: "DroppedMedia", directoryHint: .isDirectory)
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let stagedFileURL = stagingDirectoryURL.appending(
      path: sourceURL.lastPathComponent,
      directoryHint: .notDirectory
    )

    do {
      try fileManager.createDirectory(at: stagingDirectoryURL, withIntermediateDirectories: true)
      try transfer(received, to: stagedFileURL)
      return DroppedMediaFile(
        fileName: sourceURL.lastPathComponent,
        stagedFile: .success(stagedFileURL)
      )
    } catch {
      try? fileManager.removeItem(at: stagingDirectoryURL)
      return DroppedMediaFile(
        fileName: sourceURL.lastPathComponent,
        stagedFile: .failure(error)
      )
    }
  }

  /// Takes a provider-made copy, which the system deletes once the import
  /// closure returns, so a large video is not copied a second time. The
  /// user's original file is always copied.
  private static func transfer(
    _ received: ReceivedTransferredFile,
    to destinationURL: URL
  ) throws {
    let fileManager = FileManager.default
    if !received.isOriginalFile {
      do {
        try fileManager.moveItem(at: received.file, to: destinationURL)
        return
      } catch {
        // Fall through: copying needs only read access to the source.
      }
    }
    try fileManager.copyItem(at: received.file, to: destinationURL)
  }
}

nonisolated extension DroppedMediaFile: Transferable {

  /// Accepts the same media as the Files importer: `.audio` and `.movie`
  /// (which `.video` conforms to) both conform to `.audiovisualContent`.
  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(importedContentType: .audiovisualContent) { received in
      stage(received)
    }
  }
}
