#if os(macOS)
  import AVFoundation
  import CloudKitDataStack
  import Foundation
  import SwiftData
  import VerseLibrary

  struct CommandError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
  }

  struct VerseCommand: Decodable {
    struct Operation: Decodable {
      let op: String
      let id: UUID?
      let ids: [UUID]?
      let name: String?
      let title: String?
      let key: String?
      let groups: [String]?
    }

    let expires: TimeInterval
    let command: String
    let action: String?
    let query: String?
    let dryRun: Bool
    let confirm: Bool
    let wait: Bool
    let operations: [Operation]

    @MainActor
    static func run(job: URL, library: VerseLibraryRuntime) async -> Data {
      var result: [String: Any] = [:]
      do {
        let data = try Data(contentsOf: regularFile(job, "request.json"))
        let request = try JSONDecoder().decode(Self.self, from: data)
        guard request.expires >= Date.now.timeIntervalSince1970 else {
          throw CommandError("Expired request. Run the command again.")
        }
        try await request.execute(job, library, &result)
      } catch { result["error"] = error.localizedDescription }
      return (try? JSONSerialization.data(withJSONObject: result))
        ?? Data(#"{"error":"Invalid response"}"#.utf8)
    }

    private static func regularFile(_ job: URL, _ name: String) throws -> URL {
      let url = job.appendingPathComponent(name)
      guard
        try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
          == .typeRegular
      else { throw CommandError("Expected regular file \(name)") }
      return url
    }

    @MainActor
    private func execute(_ job: URL, _ library: VerseLibraryRuntime, _ result: inout [String: Any])
      async throws
    {
      if command == "sync" {
        try await sync(library, &result)
        return
      }
      let store = library.content
      let videos = try store.allVideos()
      let lists = try library.modelContainer.mainContext.fetch(FetchDescriptor<Playlist>())
      if command == "library" {
        result["items"] = videos.filter { video in
          guard let query else { return true }
          return video.title?.localizedCaseInsensitiveContains(query) == true
            || video.cachedSubtitles?.cues.contains {
              $0.text.localizedCaseInsensitiveContains(query)
            } == true
        }.map { video -> [String: Any] in
          [
            "id": video.id.uuidString, "title": video.title ?? "",
            "subtitles": video.transcript != nil,
            "videoID": video._videoID, "playlists": video.playlists.map(\.name),
          ]
        }
        result["playlists"] = lists.map { list -> [String: Any] in
          [
            "id": list.id.uuidString, "name": list.name,
            "ids": list.videos.map { $0.id.uuidString },
          ]
        }
        return
      }
      guard ["apply", "import", "playlist", "item"].contains(command), !operations.isEmpty else {
        throw CommandError("Invalid command")
      }
      let byID = Dictionary(uniqueKeysWithValues: videos.map { ($0.id, $0) })
      var byName = Dictionary(grouping: lists, by: \.name)
      var names = Set(byName.keys)
      var imports: [String: (URL, Double, Subtitle, VideoItem?)] = [:]
      var plan: [String] = []
      func checked(_ value: String?) throws -> String {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          throw CommandError("Missing or empty name, title or key")
        }
        return value
      }
      func checkList(_ name: String) throws {
        _ = try checked(name)
        guard (byName[name]?.count ?? 0) <= 1 else {
          throw CommandError("Ambiguous playlist \(name)")
        }
      }
      func item(_ id: UUID?) throws -> VideoItem {
        guard let id, let video = byID[id] else { throw CommandError("Unknown item UUID") }
        return video
      }

      // Validate the entire batch before starting any transaction, including dry runs.
      for (index, op) in operations.enumerated() {
        try Task.checkCancellation()
        switch op.op {
        case "create", "add", "remove":
          let name = try checked(op.name)
          try checkList(name)
          if op.op == "create" {
            names.insert(name)
          } else {
            guard names.contains(name), let ids = op.ids, !ids.isEmpty else {
              throw CommandError("Expected an existing playlist and non-empty ids")
            }
            for id in ids { _ = try item(id) }
          }
          plan.append("\(op.op) \(name) \(op.ids?.count ?? 0)")
        case "rename":
          let video = try item(op.id)
          plan.append("rename \(video.id) to \(try checked(op.title))")
        case "delete":
          guard command == "item", operations.count == 1, confirm || dryRun else {
            throw CommandError("Delete requires an explicit item command")
          }
          plan.append("delete \(try item(op.id).id)")
        case "import":
          let key = try checked(op.key)
          let title = try checked(op.title)
          guard command == "import", imports[key] == nil, let groups = op.groups, !groups.isEmpty
          else {
            throw CommandError("Invalid or duplicate import")
          }
          for name in groups { try checkList(name) }
          let url = try Self.regularFile(job, "\(index).m4a")
          let subtitles = try SubtitleAdapter.decode(from: Self.regularFile(job, "\(index).srt"))
          let asset = AVURLAsset(url: url)
          let seconds = try await asset.load(.duration).seconds
          guard seconds.isFinite, seconds > 0, try await asset.load(.isPlayable),
            try await !asset.loadTracks(withMediaType: .audio).isEmpty,
            !subtitles.cues.isEmpty,
            subtitles.cues.allSatisfy({
              $0.startTime >= 0 && $0.startTime < $0.endTime && $0.endTime <= seconds + 0.05
            }),
            zip(subtitles.cues, subtitles.cues.dropFirst()).allSatisfy({
              $0.endTime <= $1.startTime
            })
          else { throw CommandError("Invalid audio or subtitles for \(key)") }
          let matches = videos.filter { $0._videoID == "local-study-" + key }
          guard matches.count <= 1 else { throw CommandError("Duplicate key \(key)") }
          var existing = matches.first
          if let file = existing?.downloadedFileURL,
            FileManager.default.fileExists(atPath: file.path),
            !FileManager.default.contentsEqual(atPath: file.path, andPath: url.path)
          {
            throw CommandError("Clip id already refers to different audio: " + key)
          }
          if existing == nil {
            // The first manual Study import used a random local ID.
            let legacy = videos.filter {
              !$0.isYouTubeSource && !$0._videoID.hasPrefix("local-study-") && $0.title == title
            }
            if !legacy.isEmpty {
              guard legacy.count == 1, let video = legacy.first, let file = video.downloadedFileURL,
                FileManager.default.contentsEqual(atPath: file.path, andPath: url.path)
              else { throw CommandError("Conflicting or unavailable local item: \(title)") }
              existing = video
            }
          }
          imports[key] = (url, seconds, subtitles, existing)
          plan.append(
            "\(existing == nil ? "import" : "reuse") \(key) → \(groups.joined(separator: ", "))")
        default: throw CommandError("Unknown operation \(op.op)")
        }
      }
      result["plan"] = plan
      result["dryRun"] = dryRun
      result["completed"] = 0
      if dryRun { return }
      func playlist(_ name: String) throws -> Playlist {
        if let list = byName[name]?.first { return list }
        let list = try store.createPlaylist(name: name)
        byName[name] = [list]
        return list
      }
      for (index, op) in operations.enumerated() {
        try Task.checkCancellation()
        switch op.op {
        case "create": _ = try playlist(checked(op.name))
        case "add", "remove":
          let list = try playlist(checked(op.name))
          let selected = try (op.ids ?? []).map { try item($0) }
          if op.op == "add" {
            try store.addVideos(selected, to: list)
          } else {
            for video in selected { try store.removeVideo(video, from: list) }
          }
        case "rename":
          let video = try item(op.id)
          if video.title != op.title { try store.rename(video, to: checked(op.title)) }
        case "delete": try store.deleteHistoryItems([item(op.id)])
        case "import":
          let key = try checked(op.key)
          guard let (url, duration, subtitles, existing) = imports[key] else {
            throw CommandError("Missing import")
          }
          let video: VideoItem
          if let existing {
            video = existing
          } else {
            video = try await store.importMedia(
              from: url, title: checked(op.title), kind: .audio,
              duration: duration, importKey: key)
          }
          if video.transcript == nil {
            try store.updateEditedSubtitles(video: video, subtitles: subtitles)
          }
          for name in op.groups ?? [] { try store.addVideo(video, to: playlist(name)) }
        default: throw CommandError("Unknown operation")
        }
        result["completed"] = index + 1
      }
    }

    @MainActor
    private func sync(_ library: VerseLibraryRuntime, _ result: inout [String: Any]) async throws {
      let deadline = ContinuousClock.now + .seconds(120)
      let state = library.observation
      repeat {
        if action != "status" { await library.refresh() }
        result["pending"] = state.pendingMutationCount
        result["media"] = state.pendingAssetTransferCount
        result["syncing"] = state.isSynchronizing
        switch state.transportAvailability {
        case .available: result["availability"] = "available"
        case .starting: result["availability"] = "starting"
        case .offline: result["availability"] = "offline"
        case .accountUnavailable: result["availability"] = "accountUnavailable"
        case .accountChangeRequiresResolution:
          result["availability"] = "accountChangeRequiresResolution"
        case .degraded: result["availability"] = "degraded"
        }
        result["failures"] = try library.pendingFailureDetails()
        if let error = library.lastRefreshError ?? state.latestError?.message {
          result["lastError"] = error
        } else {
          result.removeValue(forKey: "lastError")
        }
        if action == "status" { return }
        if let error = library.lastRefreshError { throw CommandError(error) }
        if !wait { return }
        switch state.transportAvailability {
        case .accountUnavailable, .accountChangeRequiresResolution, .offline:
          throw CommandError("Check iCloud Library in Verse Settings")
        default: break
        }
        if case .available = state.transportAvailability, !state.isSynchronizing,
          state.pendingMutationCount == 0, state.pendingAssetTransferCount == 0
        {
          return
        }
        try await Task.sleep(for: .seconds(2))
      } while ContinuousClock.now < deadline
      throw CommandError("Sync did not finish within 120 seconds")
    }
  }
#endif
