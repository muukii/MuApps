import Foundation
@testable import MuAppRuntime
import Testing

@MainActor
struct AppRuntimeTests {
  private let namespace = "MuAppRuntimeTests.\(UUID())"
  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  @Test
  func simultaneousWindowsAndRelaunch() async throws {
    let key = namespace + ".preference"
    UserDefaults.standard.set(42, forKey: key)
    defer {
      UserDefaults.standard.removeObject(forKey: key)
      cleanUp()
    }

    func makeRuntime() -> AppRuntime<Int> {
      AppRuntime(namespace: namespace, root: root, migratingDefaults: [key]) { defaults in
        defaults.integer(forKey: key)
      }
    }

    do {
      let runtime = makeRuntime()
      async let window: Void = runtime.start()
      async let settings: Void = runtime.start()
      _ = await (window, settings)
      let first = try #require(runtime.result).get()
      await runtime.start()
      let second = try #require(runtime.result).get()
      #expect(first === second)
      #expect(first.services == 42)
      first.defaults.set(7, forKey: key)
      #expect(UserDefaults.standard.integer(forKey: key) == 42)
    }

    let nextLaunch = makeRuntime()
    await nextLaunch.start()
    let restored = try #require(nextLaunch.result).get()
    #expect(restored.services == 7)
    #expect(try directories().count == 1)
  }

  @Test
  func unreadableRecordDoesNotCreateAReplacement() async throws {
    defer { cleanUp() }
    let directory = root.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let record = directory.appending(path: "container.json")
    try Data("broken".utf8).write(to: record)

    let runtime = AppRuntime(namespace: namespace, root: root) { _ in
      Issue.record("An unreadable container must not start services")
    }
    await runtime.start()
    let result = try #require(runtime.result)
    #expect(throws: (any Error).self) { try result.get() }
    #expect(try directories().count == 1)
    #expect(try String(contentsOf: record, encoding: .utf8) == "broken")
  }

  @Test
  func interruptedMigrationCanRelaunch() async throws {
    let key = namespace + ".preference"
    UserDefaults.standard.set(42, forKey: key)
    defer {
      UserDefaults.standard.removeObject(forKey: key)
      cleanUp()
    }

    struct StartupError: Error {}
    do {
      let runtime = AppRuntime<Void>(namespace: namespace, root: root, migratingDefaults: [key]) { defaults in
        #expect(defaults.integer(forKey: key) == 42)
        throw StartupError()
      }
      await runtime.start()
      let result = try #require(runtime.result)
      #expect(throws: StartupError.self) { try result.get() }
    }

    let nextLaunch = AppRuntime(namespace: namespace, root: root, migratingDefaults: [key]) { defaults in
      defaults.integer(forKey: key)
    }
    await nextLaunch.start()
    let restored = try #require(nextLaunch.result).get()
    #expect(restored.services == 42)
    #expect(try directories().count == 1)
  }

  @Test
  func missingRecordPreservesSavedPreferencesUntilRecovery() async throws {
    defer { cleanUp() }
    let key = namespace + ".preference"
    func makeRuntime() -> AppRuntime<Int> {
      AppRuntime(namespace: namespace, root: root, migratingDefaults: [key]) { defaults in
        defaults.integer(forKey: key)
      }
    }

    do {
      let runtime = makeRuntime()
      await runtime.start()
      let session = try #require(runtime.result).get()
      session.defaults.set(7, forKey: key)
    }
    let directory = try #require(try directories().first)
    let record = directory.appending(path: "container.json")
    let metadata = try Data(contentsOf: record)
    try FileManager.default.removeItem(at: record)

    let nextLaunch = makeRuntime()
    await nextLaunch.start()
    let result = try #require(nextLaunch.result)
    #expect(throws: (any Error).self) { try result.get() }
    #expect(try directories() == [directory])

    try metadata.write(to: record)
    await nextLaunch.start()
    let restored = try #require(nextLaunch.result).get()
    #expect(restored.services == 7)
  }

  @Test
  func failedFactoryCanRetry() async throws {
    defer { cleanUp() }
    struct StartupError: Error {}
    var attempts = 0
    let runtime = AppRuntime(namespace: namespace, root: root) { _ in
      attempts += 1
      if attempts == 1 { throw StartupError() }
      return attempts
    }
    await runtime.start()
    let result = try #require(runtime.result)
    #expect(throws: StartupError.self) { try result.get() }
    await runtime.start()
    let session = try #require(runtime.result).get()
    #expect(session.services == 2)
  }

  private func directories() throws -> [URL] {
    try FileManager.default.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
    )
  }

  private func cleanUp() {
    for directory in (try? directories()) ?? [] {
      UserDefaults.standard.removePersistentDomain(forName: namespace + "+" + directory.lastPathComponent)
    }
    try? FileManager.default.removeItem(at: root)
  }
}
