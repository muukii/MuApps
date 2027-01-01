import BrightroomParametric
import Foundation
import Testing

@testable import Farg
@testable import FargMedia

@Suite("Linked LUT folder format filtering")
@MainActor
struct LUTLinkedFolderTests {
  @Test(arguments: [LUTCollection.base, .look])
  func mixedFolderSkipsOneDimensionalLUTs(collection: LUTCollection) async throws {
    let fixture = try LinkedFolderFixture()
    defer { fixture.removeFiles() }
    try fixture.write(LinkedFolderFixture.identity3D, to: "Before.cube")
    let linear = try fixture.write(LinkedFolderFixture.identity1D, to: "Nested/Linear.cube")
    try fixture.write(LinkedFolderFixture.identity3D, to: "Nested/ZAfter.cube")
    let library = fixture.library

    let folder = try await library.linkFolder(from: fixture.source, into: collection)

    #expect(library.linkedFolderErrors.isEmpty)
    #expect(
      Set(library.luts(in: collection).compactMap(\.linkedFolderOrigin?.relativePath))
        == ["Before.cube", "Nested/ZAfter.cube"])
    #expect(library.linkedFolders.first?.id == folder.id)
    #expect(library.linkedFolders.first?.lastScannedAt != nil)
    #expect(library.linkedFolderSyncProgress.isEmpty)
    #expect(try String(contentsOf: linear, encoding: .utf8) == LinkedFolderFixture.identity1D)
    #expect(LUTLibrary(applicationSupport: fixture.storage).luts == library.luts)
    for lut in library.luts {
      #expect(try library.feature(for: lut).dimension == 2)
    }
  }

  @Test(arguments: [LUTCollection.base, .look])
  func oneDimensionalOnlyFolderStaysLinkedAndCanLaterSupply3DLUTs(collection: LUTCollection)
    async throws
  {
    let fixture = try LinkedFolderFixture()
    defer { fixture.removeFiles() }
    try fixture.write(LinkedFolderFixture.identity1D, to: "Linear.cube")
    let library = fixture.library
    let folder = try await library.linkFolder(from: fixture.source, into: collection)

    #expect(library.luts.isEmpty)
    #expect(library.linkedFolderErrors.isEmpty)
    #expect(library.linkedFolders.first?.id == folder.id)
    #expect(library.linkedFolders.first?.lastScannedAt != nil)
    #expect(library.linkedFolderSyncProgress.isEmpty)
    #expect(LUTLibrary(applicationSupport: fixture.storage).linkedFolders == library.linkedFolders)

    try fixture.write(LinkedFolderFixture.identity3D, to: "Identity.cube")
    await library.refreshLinkedFolders()

    #expect(library.linkedFolderErrors.isEmpty)
    #expect(
      library.luts(in: collection).compactMap(\.linkedFolderOrigin?.relativePath) == [
        "Identity.cube"
      ])
  }

  @Test(arguments: [LUTCollection.base, .look])
  func refreshExcludes3DReplacedBy1DAndImports1DReplacedBy3D(collection: LUTCollection)
    async throws
  {
    let fixture = try LinkedFolderFixture()
    defer { fixture.removeFiles() }
    try fixture.write(LinkedFolderFixture.identity3D, to: "Changing.cube")
    try fixture.write(LinkedFolderFixture.identity1D, to: "Becomes3D.cube")
    try fixture.write(LinkedFolderFixture.identity3D, to: "Stable.cube")
    let library = fixture.library
    try await library.linkFolder(from: fixture.source, into: collection)
    let previous = try #require(library.luts.first { $0.name == "Changing" })
    let stable = try #require(library.luts.first { $0.name == "Stable" })
    _ = try library.feature(for: previous)
    let previousURL = fixture.storage.appendingPathComponent("LUTs")
      .appendingPathComponent(previous.storedFileName)

    try fixture.write(LinkedFolderFixture.identity1D, to: "Changing.cube")
    try fixture.write(LinkedFolderFixture.identity3D, to: "Becomes3D.cube")
    try fixture.write(LinkedFolderFixture.identity1D, to: "NewLinear.cube")
    await library.refreshLinkedFolders()

    #expect(library.linkedFolderErrors.isEmpty)
    #expect(Set(library.luts(in: collection).map(\.name)) == ["Becomes3D", "Stable"])
    #expect(library.lut(id: previous.id) == nil)
    #expect(library.lut(id: stable.id) == stable)
    #expect(FileManager.default.fileExists(atPath: previousURL.path) == false)
    #expect(throws: (any Error).self) { try library.feature(for: previous) }
    #expect(LUTLibrary(applicationSupport: fixture.storage).luts == library.luts)
  }

  @Test(arguments: [LUTCollection.base, .look])
  func malformed3DStillFailsWithoutPublishingPartialChanges(collection: LUTCollection) async throws
  {
    let fixture = try LinkedFolderFixture()
    defer { fixture.removeFiles() }
    try fixture.write(LinkedFolderFixture.identity3D, to: "Existing.cube")
    let library = fixture.library
    let folder = try await library.linkFolder(from: fixture.source, into: collection)
    let before = library.luts
    let revision = library.revision
    let lastScannedAt = library.linkedFolders.first?.lastScannedAt
    try fixture.write(LinkedFolderFixture.identity3D, to: "Added.cube")
    try fixture.write(LinkedFolderFixture.identity1D, to: "Linear.cube")
    try fixture.write("LUT_3D_SIZE 2\n0 0 0\n", to: "Malformed.cube")

    await library.refreshLinkedFolders()

    #expect(library.linkedFolderErrors[folder.id] != nil)
    #expect(library.luts == before)
    #expect(library.revision == revision)
    #expect(library.linkedFolders.first?.lastScannedAt == lastScannedAt)
    #expect(LUTLibrary(applicationSupport: fixture.storage).luts == before)
    #expect(try library.feature(for: #require(before.first)).dimension == 2)

    try fixture.write(LinkedFolderFixture.identity3D, to: "Malformed.cube")
    await library.refreshLinkedFolders()
    #expect(library.linkedFolderErrors.isEmpty)
    #expect(Set(library.luts(in: collection).map(\.name)) == ["Added", "Existing", "Malformed"])
  }

  @Test
  func individualImportStillRejectsOneDimensionalLUTs() throws {
    let fixture = try LinkedFolderFixture()
    defer { fixture.removeFiles() }
    let source = try fixture.write(LinkedFolderFixture.identity1D, to: "Linear.cube")

    #expect(throws: ColorCubeLoadingError.unsupportedLUT1DSize(line: 2)) {
      try fixture.library.importLUT(from: source, into: .base)
    }
    #expect(fixture.library.luts.isEmpty)
  }
}

/// Independent source and private directories exercise the real bookmark, scan,
/// staging, validation, and catalog transaction without changing the user's LUTs.
@MainActor
fileprivate struct LinkedFolderFixture {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  let library: LUTLibrary
  var source: URL { directory.appendingPathComponent("Source") }
  var storage: URL { directory.appendingPathComponent("Library") }

  init() throws {
    library = LUTLibrary(applicationSupport: directory.appendingPathComponent("Library"))
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
  }

  @discardableResult
  func write(_ contents: String, to relativePath: String) throws -> URL {
    let url = source.appendingPathComponent(relativePath)
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try contents.write(to: url, atomically: true, encoding: .utf8)
    return url
  }

  func removeFiles() {
    try? FileManager.default.removeItem(at: directory)
  }

  static let identity1D = """
    TITLE "Linear identity"
    LUT_1D_SIZE 2
    0 0 0
    1 1 1
    """

  static let identity3D = """
    TITLE "LUT_1D_SIZE in a title is not a directive"
    LUT_3D_SIZE 2
    0 0 0
    1 0 0
    0 1 0
    1 1 0
    0 0 1
    1 0 1
    0 1 1
    1 1 1
    """
}
