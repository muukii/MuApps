import Foundation

/// Where captures land until an app moves them or their `CapturedFile` is released.
enum CapturedFileStore {
  static let directory = URL.cachesDirectory.appending(path: "Viewfinder/Captures", directoryHint: .isDirectory)

  /// Fixed when the first camera starts. A file older than this came from an earlier process,
  /// whose tokens never got to delete it.
  private static let processStart = Date()

  static func makeURL(fileExtension: String) throws -> URL {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory.appending(path: UUID().uuidString).appendingPathExtension(fileExtension)
  }

  /// Deletes files left behind by a process that crashed or was killed before their tokens ran.
  static func sweepOrphans() {
    let cutoff = processStart
    guard
      let files = try? FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
    else { return }
    for file in files {
      let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      if modified < cutoff {
        try? FileManager.default.removeItem(at: file)
      }
    }
  }
}
