import Containerization
import Foundation
import Observation
import SwiftUI

/// One default container per application. The App owns this runtime across all of its scenes.
@MainActor
@Observable
public final class AppRuntime<Services> {

  private let runtime: ContainerRuntime<AppSession<Services>>
  @ObservationIgnored private var launch: Task<Void, Never>?
  private(set) var result: Result<AppSession<Services>, any Error>?

  public convenience init(makeServices: @escaping @MainActor () throws -> Services) {
    self.init(migratingDefaults: []) { _ in try makeServices() }
  }

  public convenience init(
    migratingDefaults keys: [String],
    makeServices: @escaping @MainActor (UserDefaults) throws -> Services
  ) {
    guard let namespace = Bundle.main.bundleIdentifier else {
      preconditionFailure("The app needs a bundle identifier for its container.")
    }
    self.init(
      namespace: namespace,
      root: .applicationSupportDirectory.appending(path: "\(namespace)/Containers"),
      migratingDefaults: keys,
      makeServices: makeServices
    )
  }

  init(
    namespace: String,
    root: URL,
    migratingDefaults keys: [String] = [],
    makeServices: @escaping @MainActor (UserDefaults) throws -> Services
  ) {
    runtime = ContainerRuntime(
      rootDirectory: .init(url: root),
      namespace: namespace,
      beforeRemoving: { _, name in
        // A lost record looks like an interrupted creation. Only reclaim values
        // that the next creation can copy again, including a partial migration.
        guard let saved = UserDefaults(suiteName: name)?.persistentDomain(forName: name) else { return }
        for (key, value) in saved {
          guard keys.contains(key),
            let original = UserDefaults.standard.object(forKey: key) as? NSObject,
            original.isEqual(value)
          else {
            throw CocoaError(.fileReadCorruptFile)
          }
        }
      }
    ) { context in
      // Only opt in settings whose readers and writers all move together.
      if context.origin == .created {
        for key in keys {
          if let value = UserDefaults.standard.object(forKey: key) {
            context.defaults.set(value, forKey: key)
          }
        }
      }
      let defaults = keys.isEmpty ? UserDefaults.standard : context.defaults
      return try AppSession(services: makeServices(defaults), defaults: defaults)
    }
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

  private func open() async throws -> AppSession<Services> {
    let report = try await runtime.bootstrap()
    if let error = report.unreadable.values.first ?? report.removalFailures.values.first {
      throw error
    }
    if let existing = runtime.entries.first {
      return try await runtime.instance(for: existing.id)
    }
    let entry = try await runtime.create(.init())
    return try await runtime.instance(for: entry.id)
  }

  public func root<Content: View>(
    @ViewBuilder content: @escaping @MainActor (Services) -> Content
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
    @ViewBuilder content: @escaping @MainActor (Services) -> Content,
    @ViewBuilder failure: @escaping @MainActor (any Error) -> Failure
  ) -> some View {
    AppRoot(runtime: self, content: content, failure: failure)
  }
}

@MainActor
final class AppSession<Services>: ContainerInstance {
  struct Configuration: Codable, Equatable {}

  let services: Services
  let defaults: UserDefaults

  init(services: Services, defaults: UserDefaults) {
    self.services = services
    self.defaults = defaults
  }
}

private struct AppRoot<Services, Content: View, Failure: View>: View {
  let runtime: AppRuntime<Services>
  let content: @MainActor (Services) -> Content
  let failure: @MainActor (any Error) -> Failure

  var body: some View {
    switch runtime.result {
    case .success(let session):
      content(session.services)
        .defaultAppStorage(session.defaults)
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
