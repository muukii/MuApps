import Containerization
import Foundation
import Observation
import SwiftUI

public struct AppConfiguration: Codable, Equatable, Sendable {
  public init() {}
}

public typealias AppContext = ContainerContext<AppConfiguration>

/// The app owns the services that run for the lifetime of this context.
public protocol AppInstance: ContainerInstance where Configuration == AppConfiguration {
  var context: AppContext { get }
  init(context: AppContext) throws
}

/// One default container per application, shared by scenes and App Intents.
@MainActor
@Observable
public final class AppRuntime<Instance: AppInstance> {

  @ObservationIgnored private var runtime: ContainerRuntime<Instance>?
  @ObservationIgnored private var launch: Task<Void, Never>?
  private let namespace: String
  private let root: () throws -> URL
  private let didOpen: (AppContext) throws -> Void
  private(set) var result: Result<Instance, any Error>?

  public var defaults: UserDefaults? {
    try? result?.get().context.defaults
  }

  public init(
    namespace: String? = Bundle.main.bundleIdentifier,
    root: (() throws -> URL)? = nil,
    didOpen: @escaping (AppContext) throws -> Void = { _ in }
  ) {
    guard let namespace else {
      preconditionFailure("The app needs a bundle identifier for its container.")
    }
    self.namespace = namespace
    self.root = root ?? { URL.applicationSupportDirectory.appending(path: "\(namespace)/Containers") }
    self.didOpen = didOpen
  }

  public func instance() async throws -> Instance {
    await start()
    guard let result else { throw CancellationError() }
    return try result.get()
  }

  func start() async {
    if let launch {
      await launch.value
      return
    }
    if case .success = result { return }

    result = nil
    // Bootstrap alone does not serialize the first two windows' create calls.
    let launch = Task {
      do {
        result = .success(try await open())
      } catch {
        result = .failure(error)
      }
      self.launch = nil
    }
    self.launch = launch
    await launch.value
  }

  private func open() async throws -> Instance {
    let runtime = try self.runtime ?? makeRuntime()
    self.runtime = runtime
    let report = try await runtime.bootstrap()
    if let error = report.unreadable.values.first ?? report.removalFailures.values.first {
      throw error
    }
    let entry: ContainerRuntime<Instance>.Entry
    if let existing = runtime.entries.first {
      entry = existing
    } else {
      entry = try await runtime.create(.init())
    }
    let instance = try await runtime.instance(for: entry.id)
    // Publish only after the runtime has committed a restorable record.
    instance.context.defaults.set(true, forKey: "MuAppRuntime.opened")
    try didOpen(instance.context)
    return instance
  }

  private func makeRuntime() throws -> ContainerRuntime<Instance> {
    let directory = try root()
    return ContainerRuntime(
      rootDirectory: .init(url: directory),
      namespace: namespace,
      beforeRemoving: { id, name in
        // The store treats missing metadata as interrupted creation. Preserve
        // user data if a previously opened container lost just its record.
        let folder = directory.appending(path: id.rawValue)
        guard !FileManager.default.fileExists(atPath: folder.appending(path: "container.json").path) else {
          return
        }
        if UserDefaults(suiteName: name)?.bool(forKey: "MuAppRuntime.opened") == true {
          throw CocoaError(.fileReadCorruptFile)
        }
      },
      makeInstance: Instance.init(context:)
    )
  }

  public func root<Content: View>(
    @ViewBuilder content: @escaping @MainActor (Instance) -> Content
  ) -> some View {
    root(content: content) { error in
      ContentUnavailableView {
        Label("Unable to Open", systemImage: "externaldrive.badge.exclamationmark")
      } description: {
        Text(error.localizedDescription)
      }
    }
  }

  public func root<Content: View, Failure: View>(
    @ViewBuilder content: @escaping @MainActor (Instance) -> Content,
    @ViewBuilder failure: @escaping @MainActor (any Error) -> Failure
  ) -> some View {
    AppRoot(runtime: self, content: content, failure: failure)
  }
}

private struct AppRoot<Instance: AppInstance, Content: View, Failure: View>: View {
  let runtime: AppRuntime<Instance>
  let content: @MainActor (Instance) -> Content
  let failure: @MainActor (any Error) -> Failure

  var body: some View {
    switch runtime.result {
    case .success(let session):
      content(session)
        .defaultAppStorage(session.context.defaults)
    case .failure(let error):
      VStack {
        failure(error)
        Button("Retry") { Task { await runtime.start() } }
      }
    case nil:
      ProgressView()
        .task { await runtime.start() }
    }
  }
}
