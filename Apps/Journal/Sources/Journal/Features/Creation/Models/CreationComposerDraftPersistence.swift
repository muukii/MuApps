import CaptureAudio
import CaptureBauhaus
import CaptureDoodle
import CapturePhoto
import CryptoKit
import Foundation
import JournalVault
import OSLog
import Observation
import TypedIdentifier

/// The recoverable part of a composer session.
///
/// This value intentionally contains only authored Root and Reply content.
/// Reply selection, field focus, Saved Entry editing, and in-flight writes are
/// all live presentation state and must be rebuilt from the current UI query.
nonisolated struct CreationComposerDraftPersistenceSnapshot: Sendable {

  /// The Home composer draft, if it contains authored content.
  var rootDraft: CardEditDraftSnapshot?

  /// Unpublished replies grouped by their stable Vault and parent Card.
  var replyDrafts: [ReplyDraft]

  var isEmpty: Bool {
    rootDraft == nil && replyDrafts.isEmpty
  }

  /// One recoverable draft beneath a parent Card.
  struct ReplyDraft: Sendable {
    let vaultID: VaultID
    let cardID: Card.TypedID
    let draft: CardEditDraftSnapshot
  }
}

/// Explicit, versioned storage representation for unpublished composer drafts.
///
/// CardEditDraft remains an observable editing model. This archive owns the
/// compatibility contract and references only files in the vault-scoped
/// composer-drafts/resources directory; no temporary source URL is encoded.
nonisolated private struct CreationComposerDraftArchive: Codable {

  static let currentFormatVersion = 2

  var formatVersion: Int
  var vaultID: UUID
  var rootDraft: Draft?
  var replyDrafts: [ReplyDraft]

  struct ReplyDraft: Codable {
    /// Stable parent Card identity used by archive format 2 and later.
    var cardID: UUID?

    /// Placement identity used only to migrate format-1 archives.
    var legacyParentEdgeID: UUID?

    var draft: Draft

    private enum CodingKeys: String, CodingKey {
      case cardID
      case legacyParentEdgeID = "parentEdgeID"
      case draft
    }

    init(cardID: UUID, draft: Draft) {
      self.cardID = cardID
      legacyParentEdgeID = nil
      self.draft = draft
    }
  }

  struct Draft: Codable {
    var id: UUID
    var createdAt: Date
    var kindRawValue: String
    var text: String
    var completedAt: Date?
    var location: Coordinate?
    var photo: Photo?
    var video: Video?
    var livePhoto: LivePhoto?
    var audio: Audio?
    var suggestion: Suggestion?
    var doodleData: Data?
    var bauhausData: Data?
  }

  /// Reference to one file owned by this archive.
  ///
  /// contentHash is present for in-memory data resources so frequent text
  /// autosaves can retain an unchanged file instead of rewriting it.
  struct Resource: Codable, Hashable {
    var id: UUID
    var pathExtension: String?
    var contentHash: String?

    var filename: String {
      guard let pathExtension, pathExtension.isEmpty == false else {
        return id.uuidString
      }
      return "\(id.uuidString).\(pathExtension)"
    }
  }

  struct PixelSize: Codable {
    var width: Double
    var height: Double

    init(_ size: CGSize) {
      width = size.width
      height = size.height
    }

    var cgSize: CGSize {
      CGSize(width: width, height: height)
    }
  }

  struct Photo: Codable {
    var image: Resource
    var pixelSize: PixelSize
  }

  struct Video: Codable {
    var file: Resource
    var pixelSize: PixelSize
    var duration: TimeInterval
    var contentTypeIdentifier: String?
    var byteSize: Int?
  }

  struct LivePhoto: Codable {
    var stillImage: Resource
    var pairedVideo: Resource
    var pixelSize: PixelSize
    var duration: TimeInterval
    var stillImageContentTypeIdentifier: String?
    var pairedVideoContentTypeIdentifier: String?
    var stillImageByteSize: Int?
    var pairedVideoByteSize: Int?
  }

  struct Audio: Codable {
    var file: Resource
    var duration: TimeInterval
    var waveform: AudioWaveform?
  }

  struct Suggestion: Codable {
    var payloadData: Data
    var mediaFilesByResourceID: [UUID: Resource]
  }
}

nonisolated extension CreationComposerDraftArchive {

  fileprivate var resources: Set<Resource> {
    var result: Set<Resource> = []

    func append(_ draft: Draft?) {
      guard let draft else { return }
      if let photo = draft.photo {
        result.insert(photo.image)
      }
      if let video = draft.video {
        result.insert(video.file)
      }
      if let livePhoto = draft.livePhoto {
        result.insert(livePhoto.stillImage)
        result.insert(livePhoto.pairedVideo)
      }
      if let audio = draft.audio {
        result.insert(audio.file)
      }
      if let suggestion = draft.suggestion {
        result.formUnion(suggestion.mediaFilesByResourceID.values)
      }
    }

    append(rootDraft)
    for replyDraft in replyDrafts {
      append(replyDraft.draft)
    }
    return result
  }

  fileprivate var resourcesByContentHash: [String: Resource] {
    resources.reduce(into: [:]) { result, resource in
      guard let contentHash = resource.contentHash else { return }
      result[contentHash] = resource
    }
  }
}

nonisolated extension CreationComposerDraftArchive.Resource {

  fileprivate static func pathExtension(
    from sourceURL: URL,
    fallback: String?
  ) -> String? {
    let sourceExtension = sourceURL.pathExtension
    return sourceExtension.isEmpty ? fallback : sourceExtension
  }
}

nonisolated extension URL {

  fileprivate var isExistingRegularFile: Bool {
    guard isFileURL else { return false }
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
      && isDirectory.boolValue == false
  }
}

/// Vault-scoped filesystem store for the explicit composer archive.
///
/// The actor serializes archive replacement and resource cleanup. It does not
/// own editable drafts; callers pass a detached snapshot at the persistence
/// boundary and receive a new detached snapshot during recovery.
actor CreationComposerDraftStore {

  /// Resolves a format-1 placement key through the current Vault topology.
  ///
  /// The migration runs on the main actor because `VaultContentStore` owns the
  /// SwiftData main context. New archives never need this compatibility path.
  typealias LegacyReplyTargetResolver =
    @MainActor @Sendable (CardEdge.TypedID) throws -> Card.TypedID?

  enum Error: Swift.Error, LocalizedError {
    case missingMediaFile(URL)
    case invalidDraftPayload

    var errorDescription: String? {
      switch self {
      case .missingMediaFile:
        return String(localized: "A draft media file is no longer available.")
      case .invalidDraftPayload:
        return String(localized: "The saved draft could not be restored.")
      }
    }
  }

  private let layout: VaultStoreLayout
  private let fileManager: FileManager
  private let logger = Logger(
    subsystem: "app.muukii.journal",
    category: "ComposerDraftPersistence"
  )

  /// Source files are often unchanged while only text changes. Retain this
  /// process-local key so an autosave does not copy the same temporary movie or
  /// recording again before the next launch.
  private var sourceFileResources: [SourceFileKey: CreationComposerDraftArchive.Resource] = [:]

  static func live() throws -> CreationComposerDraftStore {
    try CreationComposerDraftStore(layout: .appGroup())
  }

  init(
    rootDirectoryURL: URL,
    fileManager: FileManager = .default
  ) {
    self.init(
      layout: VaultStoreLayout(rootDirectoryURL: rootDirectoryURL),
      fileManager: fileManager
    )
  }

  private init(
    layout: VaultStoreLayout,
    fileManager: FileManager = .default
  ) {
    self.layout = layout
    self.fileManager = fileManager
  }

  /// Recovers only valid Root and Reply values for this Vault.
  ///
  /// A missing individual resource drops that draft instead of failing the
  /// entire archive. The next successful autosave rewrites the manifest without
  /// the unusable item.
  func load(
    for vaultID: VaultID,
    legacyReplyTargetResolver: LegacyReplyTargetResolver? = nil
  ) async throws -> CreationComposerDraftPersistenceSnapshot {
    try Task.checkCancellation()
    guard let archive = try readArchive(for: vaultID) else {
      return .init(rootDraft: nil, replyDrafts: [])
    }
    guard
      archive.formatVersion == 1
        || archive.formatVersion == CreationComposerDraftArchive.currentFormatVersion
    else {
      logger.notice("Ignoring composer archive with unsupported format version.")
      return .init(rootDraft: nil, replyDrafts: [])
    }
    guard archive.vaultID == vaultID.rawValue else {
      logger.error("Ignoring composer archive stored under a mismatched Vault directory.")
      return .init(rootDraft: nil, replyDrafts: [])
    }

    let rootDraft = archive.rootDraft.flatMap {
      try? snapshot(from: $0, in: resourceDirectoryURL(for: vaultID))
    }
    var replyDrafts: [CreationComposerDraftPersistenceSnapshot.ReplyDraft] = []
    var migratedReplyDrafts: [CreationComposerDraftArchive.ReplyDraft] = []

    for replyDraft in archive.replyDrafts {
      let cardID: Card.TypedID?
      if let rawCardID = replyDraft.cardID {
        cardID = .init(rawCardID)
      } else if archive.formatVersion == 1,
        let legacyParentEdgeID = replyDraft.legacyParentEdgeID,
        let legacyReplyTargetResolver
      {
        // A resolver failure can mean the selected Vault changed while this
        // actor was suspended. Propagate it so the format-1 archive remains
        // untouched instead of converting a transient lookup failure into
        // permanent Reply-draft loss.
        cardID = try await legacyReplyTargetResolver(.init(legacyParentEdgeID))
      } else {
        cardID = nil
      }

      guard
        let cardID,
        let draft = try? snapshot(
          from: replyDraft.draft,
          in: resourceDirectoryURL(for: vaultID)
        )
      else {
        continue
      }

      replyDrafts.append(
        CreationComposerDraftPersistenceSnapshot.ReplyDraft(
          vaultID: vaultID,
          cardID: cardID,
          draft: draft
        )
      )
      migratedReplyDrafts.append(
        CreationComposerDraftArchive.ReplyDraft(
          cardID: cardID.raw,
          draft: replyDraft.draft
        )
      )
    }

    if archive.formatVersion == 1, legacyReplyTargetResolver != nil {
      try Task.checkCancellation()
      let migratedArchive = CreationComposerDraftArchive(
        formatVersion: CreationComposerDraftArchive.currentFormatVersion,
        vaultID: archive.vaultID,
        rootDraft: rootDraft == nil ? nil : archive.rootDraft,
        replyDrafts: migratedReplyDrafts
      )
      try writeArchive(migratedArchive, for: vaultID)
      try removeUnreferencedResources(
        retaining: migratedArchive.resources,
        in: resourceDirectoryURL(for: vaultID)
      )
    }

    return .init(rootDraft: rootDraft, replyDrafts: replyDrafts)
  }

  /// Commits one archive manifest after every referenced resource is owned by
  /// the current Vault directory. An empty snapshot removes only this feature's
  /// composer-drafts directory, never the Vault's cards or media.
  func save(
    _ snapshot: CreationComposerDraftPersistenceSnapshot,
    for vaultID: VaultID
  ) throws {
    guard snapshot.isEmpty == false else {
      try remove(for: vaultID)
      return
    }

    let archiveDirectoryURL = archiveDirectoryURL(for: vaultID)
    let resourcesDirectoryURL = resourceDirectoryURL(for: vaultID)
    try fileManager.createDirectory(
      at: resourcesDirectoryURL,
      withIntermediateDirectories: true
    )

    let existingArchive = try? readArchive(for: vaultID)
    var resourcesByContentHash = existingArchive?.resourcesByContentHash ?? [:]

    let rootDraft = snapshot.rootDraft.flatMap {
      try? archiveDraft(
        from: $0,
        vaultID: vaultID,
        resourcesDirectoryURL: resourcesDirectoryURL,
        resourcesByContentHash: &resourcesByContentHash
      )
    }
    let replyDrafts: [CreationComposerDraftArchive.ReplyDraft] =
      snapshot.replyDrafts.compactMap { replyDraft -> CreationComposerDraftArchive.ReplyDraft? in
        guard
          let draft = try? archiveDraft(
            from: replyDraft.draft,
            vaultID: vaultID,
            resourcesDirectoryURL: resourcesDirectoryURL,
            resourcesByContentHash: &resourcesByContentHash
          )
        else {
          return nil
        }
        return CreationComposerDraftArchive.ReplyDraft(
          cardID: replyDraft.cardID.raw,
          draft: draft
        )
      }
    guard rootDraft != nil || replyDrafts.isEmpty == false else {
      try remove(for: vaultID)
      return
    }
    let archive = CreationComposerDraftArchive(
      formatVersion: CreationComposerDraftArchive.currentFormatVersion,
      vaultID: vaultID.rawValue,
      rootDraft: rootDraft,
      replyDrafts: replyDrafts
    )

    try fileManager.createDirectory(
      at: archiveDirectoryURL,
      withIntermediateDirectories: true
    )
    try writeArchive(archive, for: vaultID)
    try removeUnreferencedResources(
      retaining: archive.resources,
      in: resourcesDirectoryURL
    )
  }

  /// Clears the archive namespace for exactly one Vault.
  func remove(for vaultID: VaultID) throws {
    let directoryURL = archiveDirectoryURL(for: vaultID)
    guard fileManager.fileExists(atPath: directoryURL.path) else { return }
    try fileManager.removeItem(at: directoryURL)
    sourceFileResources = sourceFileResources.filter { $0.key.vaultID != vaultID.rawValue }
  }

  /// Exposed for focused tests that verify resources never remain at a
  /// temporary source path.
  func resourceDirectoryURL(for vaultID: VaultID) -> URL {
    archiveDirectoryURL(for: vaultID)
      .appending(path: "resources", directoryHint: .isDirectory)
  }

  private func archiveDirectoryURL(for vaultID: VaultID) -> URL {
    layout.vaultDirectoryURL(for: vaultID)
      .appending(path: "composer-drafts", directoryHint: .isDirectory)
  }

  private func archiveURL(for vaultID: VaultID) -> URL {
    archiveDirectoryURL(for: vaultID)
      .appending(path: "archive.json", directoryHint: .notDirectory)
  }

  private func readArchive(
    for vaultID: VaultID
  ) throws -> CreationComposerDraftArchive? {
    let archiveURL = archiveURL(for: vaultID)
    guard fileManager.fileExists(atPath: archiveURL.path) else { return nil }
    return try JSONDecoder().decode(
      CreationComposerDraftArchive.self,
      from: Data(contentsOf: archiveURL)
    )
  }

  /// Atomically replaces only the versioned manifest.
  ///
  /// Format migration reuses the already-owned resource files, while normal
  /// saves stage their resources before reaching this boundary.
  private func writeArchive(
    _ archive: CreationComposerDraftArchive,
    for vaultID: VaultID
  ) throws {
    try fileManager.createDirectory(
      at: archiveDirectoryURL(for: vaultID),
      withIntermediateDirectories: true
    )
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(archive).write(to: archiveURL(for: vaultID), options: .atomic)
  }

  private func archiveDraft(
    from snapshot: CardEditDraftSnapshot,
    vaultID: VaultID,
    resourcesDirectoryURL: URL,
    resourcesByContentHash: inout [String: CreationComposerDraftArchive.Resource]
  ) throws -> CreationComposerDraftArchive.Draft {
    let photo = try snapshot.photo.map {
      CreationComposerDraftArchive.Photo(
        image: try persist(
          data: $0.imageData,
          fallbackPathExtension: "jpg",
          resourcesDirectoryURL: resourcesDirectoryURL,
          resourcesByContentHash: &resourcesByContentHash
        ),
        pixelSize: .init($0.pixelSize)
      )
    }
    let video = try snapshot.video.map {
      CreationComposerDraftArchive.Video(
        file: try persist(
          fileAt: $0.fileURL,
          vaultID: vaultID,
          fallbackPathExtension: "mov",
          resourcesDirectoryURL: resourcesDirectoryURL
        ),
        pixelSize: .init($0.pixelSize),
        duration: $0.duration,
        contentTypeIdentifier: $0.contentTypeIdentifier,
        byteSize: $0.byteSize
      )
    }
    let livePhoto = try snapshot.livePhoto.map {
      CreationComposerDraftArchive.LivePhoto(
        stillImage: try persist(
          data: $0.stillImageData,
          fallbackPathExtension: "jpg",
          resourcesDirectoryURL: resourcesDirectoryURL,
          resourcesByContentHash: &resourcesByContentHash
        ),
        pairedVideo: try persist(
          fileAt: $0.pairedVideoFileURL,
          vaultID: vaultID,
          fallbackPathExtension: "mov",
          resourcesDirectoryURL: resourcesDirectoryURL
        ),
        pixelSize: .init($0.pixelSize),
        duration: $0.duration,
        stillImageContentTypeIdentifier: $0.stillImageContentTypeIdentifier,
        pairedVideoContentTypeIdentifier: $0.pairedVideoContentTypeIdentifier,
        stillImageByteSize: $0.stillImageByteSize,
        pairedVideoByteSize: $0.pairedVideoByteSize
      )
    }
    let audio = try snapshot.audio.map {
      CreationComposerDraftArchive.Audio(
        file: try persist(
          fileAt: $0.fileURL,
          vaultID: vaultID,
          fallbackPathExtension: "m4a",
          resourcesDirectoryURL: resourcesDirectoryURL
        ),
        duration: $0.duration,
        waveform: $0.waveform
      )
    }
    let suggestion = try archiveSuggestion(
      payload: snapshot.suggestion,
      mediaFileURLsByResourceID: snapshot.suggestionMediaFileURLsByResourceID,
      vaultID: vaultID,
      resourcesDirectoryURL: resourcesDirectoryURL
    )
    let doodleData = try snapshot.doodle.map(JSONEncoder().encode)
    let bauhausData = try snapshot.bauhaus.map(JSONEncoder().encode)

    return .init(
      id: snapshot.id.raw,
      createdAt: snapshot.createdAt,
      kindRawValue: snapshot.kind.rawValue,
      text: snapshot.text,
      completedAt: snapshot.completedAt,
      location: snapshot.location,
      photo: photo,
      video: video,
      livePhoto: livePhoto,
      audio: audio,
      suggestion: suggestion,
      doodleData: doodleData,
      bauhausData: bauhausData
    )
  }

  private func archiveSuggestion(
    payload: SuggestionCardPayload?,
    mediaFileURLsByResourceID: [UUID: URL],
    vaultID: VaultID,
    resourcesDirectoryURL: URL
  ) throws -> CreationComposerDraftArchive.Suggestion? {
    guard let payload else { return nil }

    var archivedPayload = payload
    var copiedResources: [UUID: CreationComposerDraftArchive.Resource] = [:]
    for index in archivedPayload.mediaResources.indices {
      let media = archivedPayload.mediaResources[index]
      guard
        let sourceURL = media.sourceURL(
          in: archivedPayload,
          sourceFilesByResourceID: mediaFileURLsByResourceID
        ),
        sourceURL.isExistingRegularFile
      else {
        continue
      }

      let resourceID = media.resourceID ?? UUID()
      copiedResources[resourceID] = try persist(
        fileAt: sourceURL,
        vaultID: vaultID,
        fallbackPathExtension: sourceURL.pathExtension,
        resourcesDirectoryURL: resourcesDirectoryURL
      )
      archivedPayload.mediaResources[index].resourceID = resourceID
    }

    let payloadData = try redactingTemporaryFileURLs(
      in: JSONEncoder().encode(archivedPayload)
    )
    return .init(
      payloadData: payloadData,
      mediaFilesByResourceID: copiedResources
    )
  }

  /// Replaces only file URLs embedded by the system suggestion payload.
  ///
  /// Archive resources are represented by their UUID in the manifest. The
  /// opaque replacement merely preserves required nonoptional URL fields in
  /// the system payload; posting resolves copied media by resource id first.
  private func redactingTemporaryFileURLs(in data: Data) throws -> Data {
    let value = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    return try JSONSerialization.data(
      withJSONObject: redactTemporaryFileURLs(in: value),
      options: [.sortedKeys]
    )
  }

  private func redactTemporaryFileURLs(in value: Any) -> Any {
    if let string = value as? String,
      URL(string: string)?.isFileURL == true
    {
      return "journal-draft-resource://unavailable"
    }
    if let values = value as? [Any] {
      return values.map(redactTemporaryFileURLs(in:))
    }
    if let values = value as? [String: Any] {
      return values.mapValues(redactTemporaryFileURLs(in:))
    }
    return value
  }

  private func persist(
    data: Data,
    fallbackPathExtension: String?,
    resourcesDirectoryURL: URL,
    resourcesByContentHash: inout [String: CreationComposerDraftArchive.Resource]
  ) throws -> CreationComposerDraftArchive.Resource {
    let contentHash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    if let existing = resourcesByContentHash[contentHash],
      fileManager.fileExists(
        atPath: resourcesDirectoryURL.appending(path: existing.filename).path
      )
    {
      return existing
    }

    let resource = CreationComposerDraftArchive.Resource(
      id: UUID(),
      pathExtension: normalizedPathExtension(fallbackPathExtension),
      contentHash: contentHash
    )
    try data.write(
      to: resourcesDirectoryURL.appending(path: resource.filename),
      options: .atomic
    )
    resourcesByContentHash[contentHash] = resource
    return resource
  }

  private func persist(
    fileAt sourceURL: URL,
    vaultID: VaultID,
    fallbackPathExtension: String?,
    resourcesDirectoryURL: URL
  ) throws -> CreationComposerDraftArchive.Resource {
    guard sourceURL.isExistingRegularFile else {
      throw Error.missingMediaFile(sourceURL)
    }

    if let ownedResource = resource(
      alreadyOwnedAt: sourceURL,
      resourcesDirectoryURL: resourcesDirectoryURL
    ) {
      return ownedResource
    }

    let sourceKey = try SourceFileKey(vaultID: vaultID.rawValue, sourceURL: sourceURL)
    if let existing = sourceFileResources[sourceKey],
      fileManager.fileExists(
        atPath: resourcesDirectoryURL.appending(path: existing.filename).path
      )
    {
      return existing
    }

    let resource = CreationComposerDraftArchive.Resource(
      id: UUID(),
      pathExtension: normalizedPathExtension(
        CreationComposerDraftArchive.Resource.pathExtension(
          from: sourceURL,
          fallback: fallbackPathExtension
        )
      ),
      contentHash: nil
    )
    try fileManager.copyItem(
      at: sourceURL,
      to: resourcesDirectoryURL.appending(path: resource.filename)
    )
    sourceFileResources[sourceKey] = resource
    return resource
  }

  private func resource(
    alreadyOwnedAt sourceURL: URL,
    resourcesDirectoryURL: URL
  ) -> CreationComposerDraftArchive.Resource? {
    let standardizedSourceURL = sourceURL.standardizedFileURL
    guard
      standardizedSourceURL.deletingLastPathComponent() == resourcesDirectoryURL.standardizedFileURL
    else {
      return nil
    }

    let filename = standardizedSourceURL.lastPathComponent
    let nameParts = filename.split(separator: ".", maxSplits: 1).map(String.init)
    guard let id = UUID(uuidString: nameParts[0]) else { return nil }
    return .init(
      id: id,
      pathExtension: nameParts.count == 2 ? nameParts[1] : nil,
      contentHash: nil
    )
  }

  private func removeUnreferencedResources(
    retaining resources: Set<CreationComposerDraftArchive.Resource>,
    in resourcesDirectoryURL: URL
  ) throws {
    let retainedFilenames = Set(resources.map(\.filename))
    for fileURL in try fileManager.contentsOfDirectory(
      at: resourcesDirectoryURL,
      includingPropertiesForKeys: [.isRegularFileKey]
    ) where retainedFilenames.contains(fileURL.lastPathComponent) == false {
      try fileManager.removeItem(at: fileURL)
    }
  }

  private func snapshot(
    from archiveDraft: CreationComposerDraftArchive.Draft,
    in resourcesDirectoryURL: URL
  ) throws -> CardEditDraftSnapshot {
    let kind = Card.Kind(rawValue: archiveDraft.kindRawValue) ?? .unknown
    let photo = try archiveDraft.photo.map {
      CapturedPhoto(
        imageData: try data(for: $0.image, in: resourcesDirectoryURL),
        pixelSize: $0.pixelSize.cgSize
      )
    }
    let video = try archiveDraft.video.map {
      CapturedVideo(
        fileURL: try fileURL(for: $0.file, in: resourcesDirectoryURL),
        pixelSize: $0.pixelSize.cgSize,
        duration: $0.duration,
        contentTypeIdentifier: $0.contentTypeIdentifier,
        byteSize: $0.byteSize
      )
    }
    let livePhoto = try archiveDraft.livePhoto.map {
      CapturedLivePhoto(
        stillImageData: try data(for: $0.stillImage, in: resourcesDirectoryURL),
        pairedVideoFileURL: try fileURL(for: $0.pairedVideo, in: resourcesDirectoryURL),
        pixelSize: $0.pixelSize.cgSize,
        duration: $0.duration,
        stillImageContentTypeIdentifier: $0.stillImageContentTypeIdentifier,
        pairedVideoContentTypeIdentifier: $0.pairedVideoContentTypeIdentifier,
        stillImageByteSize: $0.stillImageByteSize,
        pairedVideoByteSize: $0.pairedVideoByteSize
      )
    }
    let audio = try archiveDraft.audio.map {
      AudioRecording(
        fileURL: try fileURL(for: $0.file, in: resourcesDirectoryURL),
        duration: $0.duration,
        waveform: $0.waveform
      )
    }
    let suggestion = try archiveDraft.suggestion.map {
      let payload = try JSONDecoder().decode(
        SuggestionCardPayload.self,
        from: $0.payloadData
      )
      let mediaFilesByResourceID = $0.mediaFilesByResourceID.reduce(into: [UUID: URL]()) {
        result,
        element in
        if let resourceURL = try? fileURL(for: element.value, in: resourcesDirectoryURL) {
          result[element.key] = resourceURL
        }
      }
      return (payload, mediaFilesByResourceID)
    }
    let doodle = try archiveDraft.doodleData.map {
      try JSONDecoder().decode(DoodleDrawing.self, from: $0)
    }
    let bauhaus = try archiveDraft.bauhausData.map {
      try JSONDecoder().decode(BauhausGridDocument.self, from: $0)
    }

    try validate(
      kind: kind,
      photo: photo,
      video: video,
      livePhoto: livePhoto,
      audio: audio,
      suggestion: suggestion?.0,
      doodle: doodle,
      bauhaus: bauhaus
    )

    return CardEditDraftSnapshot(
      id: .init(archiveDraft.id),
      createdAt: archiveDraft.createdAt,
      kind: kind,
      text: archiveDraft.text,
      completedAt: archiveDraft.completedAt,
      photo: photo,
      video: video,
      livePhoto: livePhoto,
      audio: audio,
      suggestion: suggestion?.0,
      suggestionMediaFileURLsByResourceID: suggestion?.1 ?? [:],
      doodle: doodle,
      bauhaus: bauhaus,
      location: archiveDraft.location
    )
  }

  private func validate(
    kind: Card.Kind,
    photo: CapturedPhoto?,
    video: CapturedVideo?,
    livePhoto: CapturedLivePhoto?,
    audio: AudioRecording?,
    suggestion: SuggestionCardPayload?,
    doodle: DoodleDrawing?,
    bauhaus: BauhausGridDocument?
  ) throws {
    switch kind {
    case .photo where photo == nil,
      .video where video == nil,
      .livePhoto where livePhoto == nil,
      .audio where audio == nil,
      .suggestion where suggestion == nil,
      .doodle where doodle == nil,
      .bauhaus where bauhaus == nil,
      .file, .unknown:
      throw Error.invalidDraftPayload
    default:
      return
    }
  }

  private func fileURL(
    for resource: CreationComposerDraftArchive.Resource,
    in resourcesDirectoryURL: URL
  ) throws -> URL {
    let fileURL = resourcesDirectoryURL.appending(path: resource.filename)
    guard fileURL.isExistingRegularFile else {
      throw Error.missingMediaFile(fileURL)
    }
    return fileURL
  }

  private func data(
    for resource: CreationComposerDraftArchive.Resource,
    in resourcesDirectoryURL: URL
  ) throws -> Data {
    try Data(contentsOf: fileURL(for: resource, in: resourcesDirectoryURL))
  }

  private func normalizedPathExtension(_ pathExtension: String?) -> String? {
    guard let pathExtension else { return nil }
    let normalized = pathExtension.lowercased()
    let allowed = CharacterSet.alphanumerics
    guard normalized.isEmpty == false,
      normalized.unicodeScalars.allSatisfy(allowed.contains),
      normalized.count <= 12
    else {
      return nil
    }
    return normalized
  }
}

nonisolated private struct SourceFileKey: Hashable {
  let vaultID: UUID
  let standardizedPath: String
  let byteSize: Int64
  let modificationDate: Date?

  init(vaultID: UUID, sourceURL: URL) throws {
    let attributes = try FileManager.default.attributesOfItem(atPath: sourceURL.path)
    self.vaultID = vaultID
    standardizedPath = sourceURL.standardizedFileURL.path
    byteSize = (attributes[.size] as? NSNumber)?.int64Value ?? 0
    modificationDate = attributes[.modificationDate] as? Date
  }
}

/// Main-actor bridge from observable composer state to the archive actor.
///
/// Observation is registered on the session's persistence projection rather
/// than on individual SwiftUI controls, so capture sheets, inline editors, and
/// Reply-owned drafts all receive the same debounced save behavior.
@MainActor
final class CreationComposerDraftAutosaver {

  typealias StoreFactory = @MainActor () throws -> CreationComposerDraftStore

  private let storeFactory: StoreFactory
  private let logger = Logger(
    subsystem: "app.muukii.journal",
    category: "ComposerDraftAutosave"
  )

  private var store: CreationComposerDraftStore?
  private var vaultID: VaultID?
  private var observationID: UUID?
  private var pendingSaveTask: Task<Void, Never>?

  init(
    storeFactory: @escaping StoreFactory = { try CreationComposerDraftStore.live() }
  ) {
    self.storeFactory = storeFactory
  }

  convenience init(store: CreationComposerDraftStore) {
    self.init(storeFactory: { store })
  }

  /// Restores one Vault's archive before observing subsequent composer changes.
  ///
  /// The run id prevents a previous Vault's suspended load from replacing the
  /// state of a newly created CreationView.
  func restoreAndBegin(
    session: CreationComposerSession,
    vaultID: VaultID,
    legacyReplyTargetResolver: CreationComposerDraftStore.LegacyReplyTargetResolver? = nil
  ) async {
    stop()
    let runID = UUID()
    observationID = runID

    do {
      let store = try storeFactory()
      self.store = store
      self.vaultID = vaultID

      do {
        let snapshot = try await store.load(
          for: vaultID,
          legacyReplyTargetResolver: legacyReplyTargetResolver
        )
        guard observationID == runID else { return }
        session.restoreDraftPersistenceSnapshot(snapshot)
      } catch {
        guard observationID == runID else { return }
        // A corrupt or temporarily unreadable archive must not disable all
        // later saves for this composer lifetime. Leave the fresh live session
        // intact; its next observed change will replace the bad manifest.
        logger.error("Could not restore local composer drafts.")
      }

      guard observationID == runID else { return }
      observe(session: session, runID: runID)
    } catch {
      guard observationID == runID else { return }
      logger.error("Could not restore local composer drafts.")
    }
  }

  /// Immediately writes the current projection, bypassing the debounce.
  ///
  /// Successful posts and scene deactivation use this path so an already
  /// submitted draft cannot return after a relaunch.
  func flush(_ session: CreationComposerSession) async {
    pendingSaveTask?.cancel()
    pendingSaveTask = nil
    await persist(session)
  }

  /// Removes the local archive after the user explicitly discards every draft.
  func discardPersistedState() async {
    pendingSaveTask?.cancel()
    pendingSaveTask = nil
    guard let store, let vaultID else { return }

    do {
      try await store.remove(for: vaultID)
    } catch {
      logger.error("Could not discard local composer drafts.")
    }
  }

  /// Stops accepting observation callbacks for this view lifetime.
  func stop() {
    pendingSaveTask?.cancel()
    pendingSaveTask = nil
    observationID = nil
    store = nil
    vaultID = nil
  }

  private func observe(
    session: CreationComposerSession,
    runID: UUID
  ) {
    guard let vaultID, observationID == runID else { return }

    withObservationTracking {
      _ = session.draftPersistenceSnapshot(for: vaultID)
    } onChange: { [weak self, weak session] in
      Task { @MainActor in
        guard let self, let session, self.observationID == runID else { return }
        self.scheduleSave(session)
        self.observe(session: session, runID: runID)
      }
    }
  }

  private func scheduleSave(_ session: CreationComposerSession) {
    pendingSaveTask?.cancel()
    let runID = observationID
    pendingSaveTask = Task { @MainActor [weak self, weak session] in
      do {
        try await Task.sleep(for: .milliseconds(450))
      } catch {
        return
      }

      guard let self, let session, self.observationID == runID else { return }
      await self.persist(session)
    }
  }

  private func persist(_ session: CreationComposerSession) async {
    guard let store, let vaultID else { return }

    do {
      try await store.save(
        session.draftPersistenceSnapshot(for: vaultID),
        for: vaultID
      )
    } catch {
      logger.error("Could not save local composer drafts.")
    }
  }
}
