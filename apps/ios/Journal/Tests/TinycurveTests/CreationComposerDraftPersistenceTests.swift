import CapturePhoto
import Foundation
import JournalVault
import Testing
import TypedIdentifier

@testable import Tinycurve

@Suite("Creation composer draft persistence")
@MainActor
struct CreationComposerDraftPersistenceTests {

  @Test("Archive restores Root and Reply drafts without restoring active Reply selection")
  func restoresIndependentRootAndReplyDrafts() async throws {
    let fixture = try TemporaryArchiveFixture()
    defer { fixture.cleanUp() }

    let store = CreationComposerDraftStore(rootDirectoryURL: fixture.rootDirectoryURL)
    let vaultID = VaultID()
    let replyTarget = target(vaultID: vaultID, suffix: 1)
    let session = CreationComposerSession()
    let rootDraft = session.activeDraft
    rootDraft.text = "Recover this Root draft"

    session.selectReplyTarget(replyTarget)
    let replyDraft = session.activeDraft
    replyDraft.setComposerMode(.todo)
    replyDraft.text = "Recover this Reply task"
    session.cancelReply(requestFocus: false)

    try await store.save(
      session.draftPersistenceSnapshot(for: vaultID),
      for: vaultID
    )

    let recoveredSession = CreationComposerSession()
    recoveredSession.restoreDraftPersistenceSnapshot(
      try await store.load(for: vaultID)
    )

    #expect(recoveredSession.replyTarget == nil)
    #expect(recoveredSession.activeDraft.displayID == rootDraft.displayID)
    #expect(recoveredSession.activeDraft.text == "Recover this Root draft")

    recoveredSession.selectReplyTarget(replyTarget)
    #expect(recoveredSession.activeDraft.displayID == replyDraft.displayID)
    #expect(recoveredSession.activeDraft.composerMode == .todo)
    #expect(recoveredSession.activeDraft.text == "Recover this Reply task")
  }

  @Test("Format-1 placement keys migrate to Card identity without losing the Reply draft")
  func migratesPlacementKeyedReplyDraft() async throws {
    let fixture = try TemporaryArchiveFixture()
    defer { fixture.cleanUp() }

    let store = CreationComposerDraftStore(rootDirectoryURL: fixture.rootDirectoryURL)
    let vaultID = VaultID()
    let replyTarget = target(vaultID: vaultID, suffix: 7)
    let session = CreationComposerSession()
    session.selectReplyTarget(replyTarget)
    session.activeDraft.text = "Preserve the legacy Reply"
    try await store.save(
      session.draftPersistenceSnapshot(for: vaultID),
      for: vaultID
    )

    let legacyEdgeID = CardEdge.TypedID(
      UUID(uuidString: "00000000-0000-0000-0000-000000000007")!
    )
    let archiveURL = archiveURL(for: vaultID, in: fixture)
    var archive = try #require(
      JSONSerialization.jsonObject(with: Data(contentsOf: archiveURL)) as? [String: Any]
    )
    archive["formatVersion"] = 1
    var archivedReplyDrafts = try #require(archive["replyDrafts"] as? [[String: Any]])
    var archivedReplyDraft = try #require(archivedReplyDrafts.first)
    archivedReplyDraft.removeValue(forKey: "cardID")
    archivedReplyDraft["parentEdgeID"] = legacyEdgeID.raw.uuidString
    archivedReplyDrafts[0] = archivedReplyDraft
    archive["replyDrafts"] = archivedReplyDrafts
    try JSONSerialization.data(withJSONObject: archive, options: [.prettyPrinted, .sortedKeys])
      .write(to: archiveURL, options: .atomic)

    let recovered = try await store.load(
      for: vaultID,
      legacyReplyTargetResolver: { edgeID in
        #expect(edgeID == legacyEdgeID)
        return replyTarget.cardID
      }
    )
    let recoveredSession = CreationComposerSession()
    recoveredSession.restoreDraftPersistenceSnapshot(recovered)
    recoveredSession.selectReplyTarget(replyTarget)

    #expect(recoveredSession.activeDraft.text == "Preserve the legacy Reply")

    let migratedArchive = try #require(
      JSONSerialization.jsonObject(with: Data(contentsOf: archiveURL)) as? [String: Any]
    )
    #expect(migratedArchive["formatVersion"] as? Int == 2)
    let migratedReplyDrafts = try #require(
      migratedArchive["replyDrafts"] as? [[String: Any]]
    )
    let migratedReplyDraft = try #require(migratedReplyDrafts.first)
    #expect(migratedReplyDraft["cardID"] as? String == replyTarget.cardID.raw.uuidString)
    #expect(migratedReplyDraft["parentEdgeID"] == nil)
  }

  @Test("A failed format-1 topology lookup leaves the Reply archive untouched")
  func preservesLegacyArchiveWhenTopologyLookupCannotRun() async throws {
    let fixture = try TemporaryArchiveFixture()
    defer { fixture.cleanUp() }

    let store = CreationComposerDraftStore(rootDirectoryURL: fixture.rootDirectoryURL)
    let vaultID = VaultID()
    let replyTarget = target(vaultID: vaultID, suffix: 8)
    let session = CreationComposerSession()
    session.selectReplyTarget(replyTarget)
    session.activeDraft.text = "Keep this Reply until its Vault is available"
    try await store.save(
      session.draftPersistenceSnapshot(for: vaultID),
      for: vaultID
    )

    let legacyEdgeID = CardEdge.TypedID(
      UUID(uuidString: "00000000-0000-0000-0000-000000000008")!
    )
    let archiveURL = archiveURL(for: vaultID, in: fixture)
    var archive = try #require(
      JSONSerialization.jsonObject(with: Data(contentsOf: archiveURL)) as? [String: Any]
    )
    archive["formatVersion"] = 1
    var archivedReplyDrafts = try #require(archive["replyDrafts"] as? [[String: Any]])
    var archivedReplyDraft = try #require(archivedReplyDrafts.first)
    archivedReplyDraft.removeValue(forKey: "cardID")
    archivedReplyDraft["parentEdgeID"] = legacyEdgeID.raw.uuidString
    archivedReplyDrafts[0] = archivedReplyDraft
    archive["replyDrafts"] = archivedReplyDrafts
    try JSONSerialization.data(withJSONObject: archive, options: [.prettyPrinted, .sortedKeys])
      .write(to: archiveURL, options: .atomic)

    do {
      _ = try await store.load(
        for: vaultID,
        legacyReplyTargetResolver: { _ in
          throw CancellationError()
        }
      )
      Issue.record("A transient topology lookup failure must abort migration.")
    } catch is CancellationError {
      // Expected: retry after the selected Vault becomes available again.
    }

    let preservedArchive = try #require(
      JSONSerialization.jsonObject(with: Data(contentsOf: archiveURL)) as? [String: Any]
    )
    #expect(preservedArchive["formatVersion"] as? Int == 1)
    let preservedReplyDrafts = try #require(
      preservedArchive["replyDrafts"] as? [[String: Any]]
    )
    let preservedReplyDraft = try #require(preservedReplyDrafts.first)
    #expect(preservedReplyDraft["cardID"] == nil)
    #expect(preservedReplyDraft["parentEdgeID"] as? String == legacyEdgeID.raw.uuidString)
  }

  @Test("Video recovery uses the Vault-owned archive resource instead of its temporary source URL")
  func movesVideoIntoOwnedResourceDirectory() async throws {
    let fixture = try TemporaryArchiveFixture()
    defer { fixture.cleanUp() }

    let temporaryVideoURL = fixture.rootDirectoryURL
      .appending(path: "temporary-source.mov", directoryHint: .notDirectory)
    let expectedData = Data([0x00, 0x01, 0x02, 0x03])
    try expectedData.write(to: temporaryVideoURL)

    let store = CreationComposerDraftStore(rootDirectoryURL: fixture.rootDirectoryURL)
    let vaultID = VaultID()
    let session = CreationComposerSession()
    session.activeDraft.setVideo(
      CapturedVideo(
        fileURL: temporaryVideoURL,
        pixelSize: CGSize(width: 1_920, height: 1_080),
        duration: 4
      )
    )

    try await store.save(
      session.draftPersistenceSnapshot(for: vaultID),
      for: vaultID
    )
    try FileManager.default.removeItem(at: temporaryVideoURL)

    let recovered = try await store.load(for: vaultID)
    let recoveredDraft = try #require(recovered.rootDraft)
    let recoveredVideo = try #require(recoveredDraft.video)
    let resourcesDirectoryURL = await store.resourceDirectoryURL(for: vaultID)
    let archiveURL = fixture.rootDirectoryURL
      .appending(path: "Vaults", directoryHint: .isDirectory)
      .appending(path: vaultID.uuidString, directoryHint: .isDirectory)
      .appending(path: "composer-drafts", directoryHint: .isDirectory)
      .appending(path: "archive.json", directoryHint: .notDirectory)

    #expect(recoveredVideo.fileURL != temporaryVideoURL)
    #expect(
      recoveredVideo.fileURL.standardizedFileURL.deletingLastPathComponent()
        == resourcesDirectoryURL.standardizedFileURL
    )
    #expect(try Data(contentsOf: recoveredVideo.fileURL) == expectedData)
    #expect(
      String(decoding: try Data(contentsOf: archiveURL), as: UTF8.self)
        .contains(temporaryVideoURL.path) == false
    )

    let vaultDraft = try recoveredDraft.vaultDraft()
    let vaultResource = try #require(vaultDraft.mediaResources.first)
    switch vaultResource.fileTransferMode {
    case .copy:
      break
    case .move:
      Issue.record("A restored archive resource must stay available to other drafts.")
    }
  }

  @Test("Legacy Suggestion drafts retain their payload and owned media after capture removal")
  func restoresLegacySuggestionWithReferencedMedia() async throws {
    let fixture = try TemporaryArchiveFixture()
    defer { fixture.cleanUp() }

    let sourceURL = fixture.rootDirectoryURL
      .appending(path: "saved-suggestion-photo.jpg", directoryHint: .notDirectory)
    let expectedData = Data([0xFF, 0xD8, 0xFF, 0xD9])
    try expectedData.write(to: sourceURL)

    let photoElementID = UUID()
    let resourceID = UUID()
    let capturedAt = Date(timeIntervalSince1970: 1_700_000_000)
    let payload = SuggestionCardPayload(
      title: "A quiet morning",
      dateInterval: DateInterval(start: capturedAt, duration: 60),
      elements: [
        .photo(
          id: photoElementID,
          imageURL: fixture.rootDirectoryURL.appending(path: "expired-picker-photo.jpg"),
          date: capturedAt
        ),
        .reflection(id: UUID(), prompt: "What felt meaningful today?"),
      ],
      mediaResources: [
        .init(
          elementID: photoElementID,
          kind: .photoImage,
          resourceID: resourceID,
          contentType: "public.jpeg"
        )
      ]
    )
    let vaultID = VaultID()
    let session = CreationComposerSession()
    session.activeDraft.setSuggestion(payload)
    // Existing cards resolve media from their stored resource IDs after the
    // original picker URL expires.
    session.activeDraft.suggestionMediaFileURLsByResourceID = [resourceID: sourceURL]

    let store = CreationComposerDraftStore(rootDirectoryURL: fixture.rootDirectoryURL)
    try await store.save(
      session.draftPersistenceSnapshot(for: vaultID),
      for: vaultID
    )
    try FileManager.default.removeItem(at: sourceURL)

    let reopenedStore = CreationComposerDraftStore(rootDirectoryURL: fixture.rootDirectoryURL)
    let recoveredSession = CreationComposerSession()
    recoveredSession.restoreDraftPersistenceSnapshot(
      try await reopenedStore.load(for: vaultID)
    )
    let recoveredDraft = recoveredSession.activeDraft.savingSnapshot()
    let recoveredPayload = try #require(recoveredDraft.suggestion)
    let recoveredMediaURL = try #require(
      recoveredDraft.suggestionMediaFileURLsByResourceID[resourceID]
    )
    let resourcesDirectoryURL = await reopenedStore.resourceDirectoryURL(for: vaultID)

    #expect(recoveredDraft.id == session.activeDraft.displayID)
    #expect(recoveredDraft.kind == .suggestion)
    #expect(recoveredPayload.title == payload.title)
    #expect(recoveredPayload.dateInterval == payload.dateInterval)
    #expect(recoveredPayload.elements.count == payload.elements.count)
    #expect(recoveredPayload.elements.last == payload.elements.last)
    #expect(recoveredPayload.mediaResources == payload.mediaResources)
    let recoveredPhoto = try #require(recoveredPayload.elements.first)
    guard
      case .photo(let recoveredElementID, let recoveredPickerURL, let recoveredDate) =
        recoveredPhoto
    else {
      Issue.record("The restored suggestion must retain its photo element.")
      return
    }
    #expect(recoveredElementID == photoElementID)
    #expect(recoveredDate == capturedAt)
    #expect(recoveredPickerURL.isFileURL == false)
    #expect(
      recoveredMediaURL.standardizedFileURL.deletingLastPathComponent()
        == resourcesDirectoryURL.standardizedFileURL
    )
    #expect(try Data(contentsOf: recoveredMediaURL) == expectedData)

    let vaultDraft = try recoveredDraft.vaultDraft()
    #expect(vaultDraft.kind == .suggestion)
    #expect(vaultDraft.mediaResources.count == 2)
    let imageResource = try #require(
      vaultDraft.mediaResources.first(where: { $0.role == .suggestionImage })
    )
    let imageResourceID = try #require(imageResource.id)
    let authoredResource = try #require(
      vaultDraft.mediaResources.first(where: { $0.role == .authoredJSON })
    )
    let authoredData = try #require(authoredResource.data)
    let authoredPayload = try #require(SuggestionCardPayload.decode(from: authoredData))
    #expect(authoredPayload.title == payload.title)
    #expect(authoredPayload.elements == recoveredPayload.elements)
    #expect(authoredPayload.mediaResources.first?.resourceID == imageResourceID)
    #expect(imageResource.fileURL == recoveredMediaURL)
    #expect(imageResource.contentType == "public.jpeg")
    switch imageResource.fileTransferMode {
    case .copy:
      break
    case .move:
      Issue.record("Saving a restored suggestion must preserve its archived media for retries.")
    }
  }

  @Test("Missing archive media drops only the affected recovered draft")
  func ignoresDraftWhoseOwnedResourceIsMissing() async throws {
    let fixture = try TemporaryArchiveFixture()
    defer { fixture.cleanUp() }

    let store = CreationComposerDraftStore(rootDirectoryURL: fixture.rootDirectoryURL)
    let vaultID = VaultID()
    let session = CreationComposerSession()
    session.activeDraft.setPhoto(
      CapturedPhoto(
        imageData: Data([0xFF, 0xD8, 0xFF]),
        pixelSize: CGSize(width: 10, height: 10)
      )
    )

    try await store.save(
      session.draftPersistenceSnapshot(for: vaultID),
      for: vaultID
    )
    let resourcesDirectoryURL = await store.resourceDirectoryURL(for: vaultID)
    let resourceURLs = try FileManager.default.contentsOfDirectory(
      at: resourcesDirectoryURL,
      includingPropertiesForKeys: nil
    )
    for resourceURL in resourceURLs {
      try FileManager.default.removeItem(at: resourceURL)
    }

    let recovered = try await store.load(for: vaultID)

    #expect(recovered.rootDraft == nil)
    #expect(recovered.replyDrafts.isEmpty)
  }

  @Test("An empty session removes only its Vault-scoped draft archive")
  func removesArchiveWhenSessionBecomesEmpty() async throws {
    let fixture = try TemporaryArchiveFixture()
    defer { fixture.cleanUp() }

    let store = CreationComposerDraftStore(rootDirectoryURL: fixture.rootDirectoryURL)
    let vaultID = VaultID()
    let session = CreationComposerSession()
    session.activeDraft.text = "Will be discarded"
    try await store.save(
      session.draftPersistenceSnapshot(for: vaultID),
      for: vaultID
    )

    let archiveDirectoryURL = await store.resourceDirectoryURL(for: vaultID)
      .deletingLastPathComponent()
    #expect(FileManager.default.fileExists(atPath: archiveDirectoryURL.path))

    try await store.save(
      .init(rootDraft: nil, replyDrafts: []),
      for: vaultID
    )

    #expect(FileManager.default.fileExists(atPath: archiveDirectoryURL.path) == false)
  }

  @Test("Autosaver observes a nested draft mutation")
  func observesComposerDraftChanges() async throws {
    let fixture = try TemporaryArchiveFixture()
    defer { fixture.cleanUp() }

    let store = CreationComposerDraftStore(rootDirectoryURL: fixture.rootDirectoryURL)
    let autosaver = CreationComposerDraftAutosaver(store: store)
    let vaultID = VaultID()
    let session = CreationComposerSession()

    await autosaver.restoreAndBegin(session: session, vaultID: vaultID)
    session.activeDraft.text = "Saved without a control-specific callback"
    let didPersist = await archiveEventuallyContainsRootDraft(
      "Saved without a control-specific callback",
      store: store,
      vaultID: vaultID
    )
    autosaver.stop()

    #expect(didPersist)
  }

  @Test("Autosaver keeps observing after an unreadable archive")
  func savesNewChangesWhenExistingArchiveCannotBeDecoded() async throws {
    let fixture = try TemporaryArchiveFixture()
    defer { fixture.cleanUp() }

    let store = CreationComposerDraftStore(rootDirectoryURL: fixture.rootDirectoryURL)
    let vaultID = VaultID()
    let archiveDirectoryURL = await store.resourceDirectoryURL(for: vaultID)
      .deletingLastPathComponent()
    try FileManager.default.createDirectory(
      at: archiveDirectoryURL,
      withIntermediateDirectories: true
    )
    try Data("not a composer draft archive".utf8).write(
      to: archiveDirectoryURL.appending(path: "archive.json", directoryHint: .notDirectory)
    )

    let autosaver = CreationComposerDraftAutosaver(store: store)
    let session = CreationComposerSession()
    await autosaver.restoreAndBegin(session: session, vaultID: vaultID)
    session.activeDraft.text = "Replace the unreadable archive"
    let didPersist = await archiveEventuallyContainsRootDraft(
      "Replace the unreadable archive",
      store: store,
      vaultID: vaultID
    )
    autosaver.stop()

    #expect(didPersist)
  }

  private func target(
    vaultID: VaultID,
    suffix: Int
  ) -> SavedListReplyTarget {
    return SavedListReplyTarget(
      vaultID: vaultID,
      cardID: .init(
        UUID(
          uuidString: String(format: "10000000-0000-0000-0000-%012d", suffix)
        )!
      ),
      displaySummary: "Parent"
    )
  }

  private func archiveURL(
    for vaultID: VaultID,
    in fixture: TemporaryArchiveFixture
  ) -> URL {
    fixture.rootDirectoryURL
      .appending(path: "Vaults", directoryHint: .isDirectory)
      .appending(path: vaultID.uuidString, directoryHint: .isDirectory)
      .appending(path: "composer-drafts", directoryHint: .isDirectory)
      .appending(path: "archive.json", directoryHint: .notDirectory)
  }

  private func archiveEventuallyContainsRootDraft(
    _ expectedText: String,
    store: CreationComposerDraftStore,
    vaultID: VaultID
  ) async -> Bool {
    for attempt in 0..<15 {
      if let snapshot = try? await store.load(for: vaultID),
        snapshot.rootDraft?.text == expectedText
      {
        return true
      }
      guard attempt < 14 else { break }
      try? await Task.sleep(for: .milliseconds(100))
    }
    return false
  }
}

private final class TemporaryArchiveFixture {

  let rootDirectoryURL: URL

  init() throws {
    rootDirectoryURL = FileManager.default.temporaryDirectory
      .appending(
        path: "tinycurve-composer-draft-persistence-\(UUID().uuidString)",
        directoryHint: .isDirectory
      )
    try FileManager.default.createDirectory(
      at: rootDirectoryURL,
      withIntermediateDirectories: true
    )
  }

  func cleanUp() {
    try? FileManager.default.removeItem(at: rootDirectoryURL)
  }
}
