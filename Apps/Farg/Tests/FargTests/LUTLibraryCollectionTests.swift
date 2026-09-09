import Foundation
import Testing

@testable import Farg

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
  func movingAndUnlinkingOneRootLeavesTheOtherCollectionIntact() throws {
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
    let plan = LUTFolderSyncPlan.make(
      folder: folders[0], scannedFiles: [], currentLUTs: library.luts)
    #expect(plan.changes.map(\.existingLUTID) == [base.id])
    try library.moveFolder(id: folders[0].id, to: .look)
    #expect(library.luts(in: .base).isEmpty)
    #expect(library.lut(id: base.id)?.collection == .look)
    #expect(library.lut(id: base.id)?.linkedFolderOrigin == base.linkedFolderOrigin)
    // Pass the pre-move value to also exercise stale presentation snapshots.
    try library.unlinkFolder(folders[0])
    #expect(library.importedLUTs(in: .look).map(\.id) == [base.id])
    #expect(library.lut(id: look.id) == look)
    #expect(library.linkedFolders.map(\.id) == [folders[1].id])
    let restored = LUTLibrary(applicationSupport: fixture.directory)
    #expect(restored.importedLUTs(in: .look).map(\.id) == [base.id])
    #expect(restored.linkedFolderCollections(in: .look).map(\.id) == [folders[1].id])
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
