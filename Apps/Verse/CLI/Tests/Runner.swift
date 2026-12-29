import Foundation
import VerseLibrary

@main struct TestRunner {
  @MainActor static func main() async throws {
    let root = URL(fileURLWithPath: CommandLine.arguments[1])
    let lib = try VerseLibraryRuntime(rootURL: root, inMemory: true, syncEnabled: false)
    let inbox = VerseCommandInbox(library: lib, directory: root)
    inbox.connect(root.appendingPathComponent("inbox"))
    if let e = inbox.error {
      print(e)
      exit(1)
    }
    print("Connected")
    fflush(stdout)
    for _ in 0..<1200 {
      try await Task.sleep(for: .milliseconds(250))
      if let e = inbox.error {
        print(e)
        exit(2)
      }
      if FileManager.default.fileExists(atPath: root.appendingPathComponent("stop").path) { break }
    }
    await inbox.shutdown()
    await lib.shutdown()
  }
}
