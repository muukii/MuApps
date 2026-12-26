import Containerization
import Foundation
@testable import MuAppRuntime
import Testing

@MainActor
private final class TestApp: AppInstance {
  let context: AppContext
  private(set) var starts = 0
  private(set) var stopped = false
  private var worker: Task<Void, Never>?

  init(context: AppContext) {
    self.context = context
  }

  func start() async {
    starts += 1
    worker = Task {
      try? await Task.sleep(for: .seconds(60))
      stopped = true
    }
  }

  func shutdown() async {
    worker?.cancel()
    await worker?.value
  }
}

@MainActor
struct AppRuntimeTests {
  private let namespace = "MuAppRuntimeTests.\(UUID())"
  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  private func makeRuntime() -> AppRuntime<TestApp> {
    AppRuntime(namespace: namespace, root: { root })
  }

  @Test
  func simultaneousWindowsAndRelaunch() async throws {
    let key = namespace + ".preference"
    UserDefaults.standard.set(42, forKey: key)
    defer {
      UserDefaults.standard.removeObject(forKey: key)
      cleanUp()
    }
    do {
      let runtime = makeRuntime()
      async let window = runtime.instance()
      async let settings = runtime.instance()
      let (first, second) = try await (window, settings)
      #expect(first === second)
      #expect(first.starts == 1)
      #expect(first.context.defaults.object(forKey: key) == nil)
      first.context.defaults.set(7, forKey: key)
      #expect(UserDefaults.standard.integer(forKey: key) == 42)
      await first.shutdown()
    }

    let restored = try await makeRuntime().instance()
    #expect(restored.context.defaults.integer(forKey: key) == 7)
    #expect(try directories().count == 1)
    await restored.shutdown()
  }

  @Test
  func retirementOnlyStopsTheSelectedContainer() async throws {
    defer { cleanUp() }
    let runtime = ContainerRuntime<TestApp>(
      rootDirectory: .init(url: root), namespace: namespace, makeInstance: TestApp.init(context:)
    )
    let first = try await runtime.create(.init())
    let second = try await runtime.create(.init())
    let a = try #require(first.instance)
    let b = try #require(second.instance)
    a.context.defaults.set(42, forKey: "preference")
    try Data([1]).write(to: a.context.directory.appending(path: "media"))
    #expect(b.context.defaults.object(forKey: "preference") == nil)
    #expect(!FileManager.default.fileExists(atPath: b.context.directory.appending(path: "media").path))
    try await runtime.retire(first.id)
    #expect(a.stopped)
    #expect(!b.stopped)
    #expect(b.context.phase == .active)
    try await runtime.retire(second.id)
    #expect(b.stopped)
  }

  @Test
  func unreadableRecordDoesNotCreateAReplacement() async throws {
    defer { cleanUp() }
    let directory = root.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let record = directory.appending(path: "container.json")
    try Data("broken".utf8).write(to: record)

    await #expect(throws: (any Error).self) { try await makeRuntime().instance() }
    #expect(try directories().count == 1)
    #expect(try String(contentsOf: record, encoding: .utf8) == "broken")
  }

  @Test
  func missingRecordPreservesSavedPreferencesUntilRecovery() async throws {
    defer { cleanUp() }
    let key = namespace + ".preference"
    do {
      let instance = try await makeRuntime().instance()
      instance.context.defaults.set(7, forKey: key)
      await instance.shutdown()
    }
    let directory = try #require(try directories().first)
    let record = directory.appending(path: "container.json")
    let metadata = try Data(contentsOf: record)
    try FileManager.default.removeItem(at: record)

    let nextLaunch = makeRuntime()
    await #expect(throws: (any Error).self) { try await nextLaunch.instance() }
    #expect(try directories() == [directory])

    try metadata.write(to: record)
    let restored = try await nextLaunch.instance()
    #expect(restored.context.defaults.integer(forKey: key) == 7)
    await restored.shutdown()
  }

  @Test
  func failedPublicationRetriesWithoutStartingAnotherInstance() async throws {
    defer { cleanUp() }
    struct StartupError: Error {}
    var attempts = 0
    let runtime = AppRuntime<TestApp>(namespace: namespace, root: { root }) { _ in
      attempts += 1
      if attempts == 1 { throw StartupError() }
    }
    await #expect(throws: StartupError.self) { try await runtime.instance() }
    let instance = try await runtime.instance()
    #expect(attempts == 2)
    #expect(instance.starts == 1)
    #expect(try directories().count == 1)
    await instance.shutdown()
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
