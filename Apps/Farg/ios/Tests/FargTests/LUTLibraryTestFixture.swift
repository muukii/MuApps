import Foundation

@testable import Farg
@testable import FargMedia

/// A private library and synthetic identity LUT, independent of shipped assets.
@MainActor
struct LUTLibraryTestFixture {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  let library: LUTLibrary

  init() {
    library = LUTLibrary(applicationSupport: directory)
  }

  func removeFiles() {
    try? FileManager.default.removeItem(at: directory)
  }

  @discardableResult
  func importIdentity(into collection: LUTCollection = .look) throws -> LUT {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let source = directory.appendingPathComponent("Identity.cube")
    try """
    TITLE "Synthetic identity for tests"
    LUT_3D_SIZE 2
    0 0 0
    1 0 0
    0 1 0
    1 1 0
    0 0 1
    1 0 1
    0 1 1
    1 1 1
    """.write(to: source, atomically: true, encoding: .utf8)
    return try library.importLUT(from: source, into: collection)
  }
}
