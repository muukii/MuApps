import BrightroomParametric
import Foundation
import StateGraph
import Testing

@testable import Farg
@testable import FargMedia

@Suite("Independent Base and Look LUT collections")
@MainActor
struct LUTLibraryCollectionTests {
  @Test
  func freshLibraryHasNoStarterAndDoesNotReinstallDeletedImports() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    #expect(fixture.library.luts.isEmpty)
    #expect(fixture.library.linkedFolders.isEmpty)
    #expect(Bundle.main.url(forResource: "AppleLog1 Example", withExtension: "cube") == nil)
    let lut = try fixture.importIdentity(into: .base)
    try fixture.library.delete(lut)
    #expect(LUTLibrary(applicationSupport: fixture.directory).luts.isEmpty)
  }

  @Test
  func sameFileCanBeImportedIntoBothCollectionsAndSurvivesRestart() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let base = try fixture.importIdentity(into: .base)
    let look = try fixture.importIdentity(into: .look)
    #expect(base.id != look.id)
    #expect(base.contentDigest == look.contentDigest)
    #expect(base.storedFileName.hasPrefix("base/"))
    #expect(look.storedFileName.hasPrefix("look/"))
    let restored = LUTLibrary(applicationSupport: fixture.directory)
    #expect(restored.luts(in: .base) == [base])
    #expect(restored.importedLUTs(in: .look) == [look])
    try restored.delete(base)
    #expect(restored.luts(in: .base).isEmpty)
    #expect(restored.luts(in: .look) == [look])
    #expect(
      FileManager.default.fileExists(
        atPath: fixture.directory.appendingPathComponent("LUTs").appendingPathComponent(
          look.storedFileName
        ).path))
  }

  @Test
  func movingImportPreservesBytesContractAndExistingGrade() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let library = fixture.library
    let lut = try fixture.importIdentity()
    try library.setColorSpaceContract(
      for: lut.id,
      inputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id,
      outputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id
    )
    let before = try #require(library.lut(id: lut.id))
    let data = try Data(
      contentsOf: fixture.directory.appendingPathComponent("LUTs").appendingPathComponent(
        before.storedFileName))
    let model = EditorViewModel(
      library: library,
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: [],
      initialInputConversionMode: .baseLUT,
      initialSelectedBaseLUTID: lut.id,
      initialSelectedLookLUTID: lut.id
    )
    try library.move(before, to: .base)
    model.reconcileSelectedLUTs()
    let moved = try #require(library.lut(id: lut.id))
    #expect(library.importedLUTs(in: .look).isEmpty)
    #expect(library.importedLUTs(in: .base) == [moved])
    #expect(moved.colorSpaceContract == before.colorSpaceContract)
    #expect(moved.contentDigest == before.contentDigest)
    #expect(
      try Data(
        contentsOf: fixture.directory.appendingPathComponent("LUTs").appendingPathComponent(
          moved.storedFileName)) == data)
    #expect(model.selectedBaseLUTID == lut.id)
    #expect(model.selectedLookLUTID == lut.id)
    #expect(try ColorGradeIntentConfiguration.lut(id: lut.id, in: library) == moved)
    #expect(LUTLibrary(applicationSupport: fixture.directory).luts(in: .base) == [moved])
  }

  @Test
  func legacyFilesAndFoldersDefaultToLookWithoutGuessingOrDeletingCopies() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    var lut = try fixture.importIdentity()
    lut.id = "farg.bundled.apple-log1-example"
    let folder = LUTFolderLink(
      id: "legacy-folder", displayName: "Base LUTs", bookmarkData: Data(), lastScannedAt: nil
    )
    try writeIndex(luts: [lut], folders: [folder], at: fixture.directory, omittingCollection: true)
    let restored = LUTLibrary(applicationSupport: fixture.directory)
    #expect(restored.luts(in: .base).isEmpty)
    #expect(restored.luts(in: .look).map(\.id) == [lut.id])
    #expect(restored.linkedFolderCollections(in: .look).map(\.id) == [folder.id])
    #expect(restored.linkedFolderCollections(in: .base).isEmpty)
    #expect(
      FileManager.default.fileExists(
        atPath: fixture.directory.appendingPathComponent("LUTs").appendingPathComponent(
          lut.storedFileName
        ).path))
    try restored.moveFolder(id: folder.id, to: .base)
    #expect(
      LUTLibrary(applicationSupport: fixture.directory).linkedFolders.first?.collection == .base)
  }

  @Test
  func movingAndUnlinkingOneRootLeavesTheOtherCollectionIntact() async throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let fingerprint = LUTFileFingerprint(byteCount: 20, modificationDate: nil)
    let folders = [
      LUTFolderLink(
        id: "base-root", displayName: "LUTs", bookmarkData: Data([1]), lastScannedAt: nil,
        collection: .base),
      LUTFolderLink(
        id: "look-root", displayName: "LUTs", bookmarkData: Data([1]), lastScannedAt: nil,
        collection: .look),
    ]
    var base = try fixture.importIdentity(into: .base)
    var look = try fixture.importIdentity(into: .look)
    base.linkedFolderOrigin = .init(
      folderID: folders[0].id, relativePath: "Nested/Identity.cube", fingerprint: fingerprint)
    look.linkedFolderOrigin = .init(
      folderID: folders[1].id, relativePath: "Nested/Identity.cube", fingerprint: fingerprint)
    try writeIndex(luts: [base, look], folders: folders, at: fixture.directory)
    let library = LUTLibrary(applicationSupport: fixture.directory)
    #expect(library.importedLUTs.isEmpty)
    #expect(library.linkedFolderCollections(in: .base).map(\.id) == [folders[0].id])
    #expect(library.linkedFolderCollections(in: .look).map(\.id) == [folders[1].id])
    var observedMemberships: [[LUTCollection?]] = []
    let subscription = withGraphTracking {
      withGraphTrackingMap(
        {
          [
            library.lut(id: base.id)?.collection,
            library.linkedFolders.first { $0.id == folders[0].id }?.collection,
            library.linkedFolderCollections.first { $0.id == folders[0].id }?.collection,
            library.importedLUTs.first { $0.id == base.id }?.collection,
          ]
        },
        onChange: { observedMemberships.append($0) }
      )
    }
    defer { subscription.cancel() }

    // Await delivery before the next action so distinct catalog commits cannot
    // coalesce and hide a missing observation of either move or unlink.
    func waitForMembership(_ expected: [LUTCollection?]) async {
      for _ in 0..<10_000 {
        guard observedMemberships.last != expected else { return }
        await Task.yield()
      }
      Issue.record("Timed out waiting for library membership observation.")
    }

    let plan = LUTFolderSyncPlan.make(
      folder: folders[0], scannedFiles: [], currentLUTs: library.luts)
    #expect(plan.changes.map(\.existingLUTID) == [base.id])
    try library.moveFolder(id: folders[0].id, to: .look)
    await waitForMembership([.look, .look, .look, nil])
    #expect(observedMemberships == [[.base, .base, .base, nil], [.look, .look, .look, nil]])
    #expect(library.luts(in: .base).isEmpty)
    #expect(library.lut(id: base.id)?.collection == .look)
    #expect(library.lut(id: base.id)?.linkedFolderOrigin == base.linkedFolderOrigin)
    // Pass the pre-move value to also exercise stale presentation snapshots.
    try library.unlinkFolder(folders[0])
    await waitForMembership([.look, nil, nil, .look])
    #expect(observedMemberships.count == 3)
    #expect(library.importedLUTs(in: .look).map(\.id) == [base.id])
    #expect(library.lut(id: look.id) == look)
    #expect(library.linkedFolders.map(\.id) == [folders[1].id])
    let restored = LUTLibrary(applicationSupport: fixture.directory)
    #expect(restored.importedLUTs(in: .look).map(\.id) == [base.id])
    #expect(restored.linkedFolderCollections(in: .look).map(\.id) == [folders[1].id])
  }

  @Test
  func failedIndexWritePreservesMembershipRevisionAndPrivateFiles() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let folder = LUTFolderLink(
      id: "linked-root", displayName: "LUTs", bookmarkData: Data(), lastScannedAt: nil
    )
    var linked = try fixture.importIdentity()
    linked.linkedFolderOrigin = .init(
      folderID: folder.id, relativePath: "Identity.cube",
      fingerprint: .init(byteCount: 20, modificationDate: nil)
    )
    let imported = try fixture.importIdentity(into: .base)
    try writeIndex(luts: [linked, imported], folders: [folder], at: fixture.directory)
    let library = LUTLibrary(applicationSupport: fixture.directory)
    let beforeLUTs = library.luts
    let beforeHierarchy = library.linkedFolderCollections
    let beforeRevision = library.revision
    let storedURL = fixture.directory.appendingPathComponent("LUTs")
      .appendingPathComponent(imported.storedFileName)
    let beforeBytes = try Data(contentsOf: storedURL)

    // A nonempty directory at the index path reliably rejects atomic writes,
    // without a mock persistence service or permission-dependent failures.
    let indexURL = fixture.directory.appendingPathComponent("lut-library.json")
    try FileManager.default.removeItem(at: indexURL)
    try FileManager.default.createDirectory(at: indexURL, withIntermediateDirectories: true)
    try Data([1]).write(to: indexURL.appendingPathComponent("occupied"))

    #expect(throws: (any Error).self) { try library.moveFolder(id: folder.id, to: .base) }
    #expect(throws: (any Error).self) { try library.delete(imported) }
    #expect(library.luts == beforeLUTs)
    #expect(library.linkedFolders == [folder])
    #expect(library.linkedFolderCollections == beforeHierarchy)
    #expect(library.importedLUTs == [imported])
    #expect(library.revision == beforeRevision)
    #expect(try Data(contentsOf: storedURL) == beforeBytes)

    let baseDirectory = storedURL.deletingLastPathComponent()
    let originalFiles = try FileManager.default.contentsOfDirectory(atPath: baseDirectory.path)
    #expect(throws: (any Error).self) {
      try library.importLUT(
        from: fixture.directory.appendingPathComponent("Identity.cube"), into: .base)
    }
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: baseDirectory.path) == originalFiles)
    #expect(library.luts == beforeLUTs)
    #expect(library.revision == beforeRevision)
  }

  @Test
  func folderOnlyAndUnchangedUpdatesKeepTheRenderRevision() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let lut = try fixture.importIdentity()
    let folder = LUTFolderLink(
      id: "empty-root", displayName: "LUTs", bookmarkData: Data(), lastScannedAt: nil
    )
    try writeIndex(luts: [lut], folders: [folder], at: fixture.directory)
    let library = LUTLibrary(applicationSupport: fixture.directory)
    let revision = library.revision

    try library.moveFolder(id: folder.id, to: .base)
    try library.move(lut, to: .look)
    #expect(library.revision == revision)
    #expect(library.linkedFolderCollections(in: .base).map(\.id) == [folder.id])

    try library.move(lut, to: .base)
    #expect(library.revision == revision + 1)
    let restored = LUTLibrary(applicationSupport: fixture.directory)
    #expect(restored.luts(in: .base).map(\.id) == [lut.id])
    #expect(restored.linkedFolders.first?.collection == .base)
  }

  @Test
  func metadataMovesRetainDecodedFeaturesAndDeletionEvictsThem() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let lut = try fixture.importIdentity()
    let before = try fixture.library.feature(for: lut)
    let storedURL = fixture.directory.appendingPathComponent("LUTs")
      .appendingPathComponent(lut.storedFileName)
    // With the test payload removed, successful materialization proves that
    // metadata-only moves and contract edits retained the decoded feature.
    try FileManager.default.removeItem(at: storedURL)
    try fixture.library.move(lut, to: .base)
    try fixture.library.setColorSpaceContract(
      for: lut.id,
      inputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id,
      outputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id
    )
    let updated = try #require(fixture.library.lut(id: lut.id))
    #expect(try fixture.library.feature(for: updated).cubeData == before.cubeData)
    try fixture.library.delete(updated)
    #expect(throws: (any Error).self) { try fixture.library.feature(for: updated) }
  }

  /// Writes a prior-launch payload to exercise the real decoder and persistence.
  private func writeIndex(
    luts: [LUT], folders: [LUTFolderLink], at directory: URL,
    omittingCollection: Bool = false
  ) throws {
    var entries =
      try JSONSerialization.jsonObject(with: JSONEncoder().encode(luts)) as! [[String: Any]]
    var links =
      try JSONSerialization.jsonObject(with: JSONEncoder().encode(folders)) as! [[String: Any]]
    if omittingCollection {
      for index in entries.indices { entries[index]["collection"] = nil }
      for index in links.indices { links[index]["collection"] = nil }
    }
    let data = try JSONSerialization.data(withJSONObject: ["luts": entries, "linkedFolders": links])
    try data.write(to: directory.appendingPathComponent("lut-library.json"), options: .atomic)
  }
}
