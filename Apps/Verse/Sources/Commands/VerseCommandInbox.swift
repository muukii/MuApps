#if os(macOS)
  import AppKit
  import SwiftUI
  import VerseLibrary

  struct VerseCommandSettings: View {
    @Environment(VerseCommandInbox.self) private var inbox

    var body: some View {
      Section("Command Line") {
        if let path = inbox.path {
          Text(path).textSelection(.enabled)
          Button("Disconnect", role: .destructive) { inbox.disconnect() }
        } else {
          Button("Connect CLI Folder…") { inbox.selectFolder() }
          Text(
            "Run verse init and select its private folder. Processes with write access can read, edit and delete your synced library."
          )
          .font(.caption)
        }
        if let error = inbox.error { Text(error).foregroundStyle(.red) }
      }
      .disabled(inbox.busy)
    }
  }

  @MainActor @Observable
  final class VerseCommandInbox {
    private let library: VerseLibraryRuntime
    private let bookmark: URL
    private var folder: URL?
    private var source: (any DispatchSourceFileSystemObject)?
    private var worker: Task<Void, Never>?
    private(set) var error: String?
    var path: String? { folder?.path }
    var busy: Bool { worker != nil }

    init(library: VerseLibraryRuntime, directory: URL) {
      self.library = library
      bookmark = directory.appendingPathComponent("CommandFolder.bookmark")
    }

    func selectFolder() {
      let panel = NSOpenPanel()
      panel.canChooseFiles = false
      panel.canChooseDirectories = true
      panel.allowsMultipleSelection = false
      panel.prompt = "Allow Library Commands"
      panel.message =
        "Choose the private folder created by verse init. Writers can delete synced content."
      guard panel.runModal() == .OK, let url = panel.url else { return }
      connect(url)
    }

    func restore() {
      guard folder == nil, let data = try? Data(contentsOf: bookmark) else { return }
      do {
        var stale = false
        let url = try URL(
          resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
          relativeTo: nil, bookmarkDataIsStale: &stale)
        connect(url)
      } catch { self.error = error.localizedDescription }
    }

    func connect(_ url: URL) {
      let scoped = url.startAccessingSecurityScopedResource()
      do {
        try validate(url)
        let data = try url.bookmarkData(
          options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        try data.write(to: bookmark, options: .atomic)
        let fd = open(url.path, O_EVTONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
        let observer = DispatchSource.makeFileSystemObjectSource(
          fileDescriptor: fd, eventMask: .write, queue: .main)
        observer.setCancelHandler {
          close(fd)
          if scoped { url.stopAccessingSecurityScopedResource() }
        }
        observer.setEventHandler { [weak self] in self?.schedule() }
        folder = url
        source = observer
        error = nil
        observer.resume()
        schedule()
      } catch {
        if scoped { url.stopAccessingSecurityScopedResource() }
        self.error = error.localizedDescription
      }
    }

    private func validate(_ url: URL, requireMarker: Bool = true) throws {
      let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
      guard attrs[.ownerAccountID] as? UInt32 == getuid(),
        attrs[.posixPermissions] as? Int == 0o700,
        attrs[.type] as? FileAttributeType == .typeDirectory,
        !requireMarker
          || FileManager.default.fileExists(atPath: url.appendingPathComponent(".verse-cli").path)
      else { throw CommandError("Select a private folder created by verse init.") }
    }

    func disconnect() {
      do {
        try FileManager.default.removeItem(at: bookmark)
        stop()
      } catch { self.error = error.localizedDescription }
    }

    private func stop() {
      source?.cancel()
      source = nil
      folder = nil
      error = nil
    }

    func shutdown() async {
      worker?.cancel()
      await worker?.value
      stop()
    }

    private func schedule() {
      guard worker == nil, let folder else { return }
      worker = Task {
        defer { worker = nil }
        do {
          let files = FileManager.default
          while !Task.isCancelled {
            try validate(folder)
            let entries = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            guard
              let flag = entries.first(where: {
                $0.pathExtension == "ready"
                  && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil
              })
            else { break }
            let job = flag.deletingPathExtension()
            try validate(job, requireMarker: false)
            // Renaming claims the request before the client can time out and withdraw it.
            do { try files.moveItem(at: flag, to: job.appendingPathComponent("running")) } catch
              where !files.fileExists(atPath: flag.path)
            { continue }
            let reply = await VerseCommand.run(job: job, library: library)
            try reply.write(to: job.appendingPathComponent("reply.json"), options: .atomic)
          }
        } catch { self.error = error.localizedDescription }
      }
    }
  }
#endif
