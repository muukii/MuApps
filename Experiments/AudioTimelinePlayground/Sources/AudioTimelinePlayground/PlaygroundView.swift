import AudioTimeline
import AVFAudio
import Combine
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct PlaygroundView: View {

  @Environment(\.scenePhase) private var scenePhase
  @State private var session: PlaygroundSession?
  @State private var startupError: String?

  var body: some View {
    NavigationStack {
      Group {
        if let session {
          SessionView(session: session)
        } else if let startupError {
          ContentUnavailableView("Cannot open session", systemImage: "exclamationmark.triangle", description: Text(startupError))
        } else {
          ProgressView("Preparing audio…")
        }
      }
      .navigationTitle("Audio Timeline")
      .task {
        guard session == nil else { return }
        do {
          let session = try PlaygroundSession()
          session.perform { try session.open() }
          self.session = session
        } catch {
          startupError = error.localizedDescription
        }
      }
      .onChange(of: scenePhase) { _, phase in
        switch phase {
        case .background:
          session?.suspend()
        case .active, .inactive:
          break
        @unknown default:
          break
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
        if let value = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: value)
        {
          switch type {
          case .began:
            session?.suspend()
          case .ended:
            break
          @unknown default:
            break
          }
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { notification in
        if let value = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
          let reason = AVAudioSession.RouteChangeReason(rawValue: value)
        {
          switch reason {
          case .oldDeviceUnavailable:
            session?.suspend()
          default:
            break
          }
        }
      }
    }
  }

  private struct SessionView: View {

    @Environment(\.scenePhase) private var scenePhase
    @Bindable private var session: PlaygroundSession
    @State private var isImporting = false
    @State private var requestsRecording = false
    @State private var isConfirmingRestore = false
    @State private var isConfirmingDemo = false
    @State private var scrubPosition: Double?
    @State private var loopStart = 0.0
    @State private var loopEnd = 4.0
    @State private var alignmentMilliseconds = 0.0
    @State private var editedClip: AudioTimeline.Clip?

    private var timeline: AudioTimeline { session.timeline }

    init(session: PlaygroundSession) {
      self.session = session
    }

    var body: some View {
      Form {
        transport
        loop

        Section {
          Picker("Record into", selection: $session.recordingTrackID) {
            Text("Select a track").tag(UUID?.none)

            ForEach(timeline.document.tracks) { track in
              Text(track.name).tag(Optional(track.id))
            }
          }
          .disabled(timeline.isRecording || requestsRecording)

          Stepper("Alignment: \(alignmentMilliseconds, specifier: "%.0f") ms", value: $alignmentMilliseconds, in: -500...500, step: 10)
            .disabled(timeline.isRecording || requestsRecording)

          Button {
            if timeline.isRecording {
              session.perform { try session.finishRecording() }
            } else {
              requestsRecording = true
            }
          } label: {
            Label(
              timeline.isRecording ? "Finish take" : "Record over audio",
              systemImage: timeline.isRecording ? "stop.circle.fill" : "record.circle"
            )
            .foregroundStyle(.red)
          }
          .disabled(requestsRecording || timeline.document.duration == 0 || session.recordingTrackID == nil)
        } header: {
          Text("Microphone")
        } footer: {
          Text("Use headphones to avoid recording the reference through the speaker. Positive alignment places your voice later. Pause suspends capture; Finish take adds its regions to the track and saves.")
        }

        ForEach(timeline.document.tracks) { track in
          trackSection(track)
        }

        Section {
          Button("Import audio", systemImage: "square.and.arrow.down") { isImporting = true }

          Button("Add recording track", systemImage: "plus") {
            session.perform { try session.addTrack() }
          }
        }
        .disabled(timeline.isRecording || requestsRecording)

        Section {
          Button("Save session", systemImage: "internaldrive") {
            session.perform { try session.save() }
          }
          .disabled(!session.hasLoadedSession)

          Button("Restore saved session", systemImage: "arrow.counterclockwise") { isConfirmingRestore = true }

          Button("Load 16-second demo", systemImage: "music.note") { isConfirmingDemo = true }
        } header: {
          Text("Session")
        } footer: {
          Text("\(session.status). Files and document.json are kept in this app’s Files folder. Save keeps track edits; Restore reloads the snapshot paused at zero. Backgrounding also saves. Media files are never automatically deleted.")
        }
        .disabled(timeline.isRecording || requestsRecording)
      }
      .fileImporter(isPresented: $isImporting, allowedContentTypes: [.audio]) { result in
        session.perform { try session.importAudio(from: result.get()) }
      }
      .sheet(item: $editedClip) { clip in
        ClipEditor(clip: clip) { position in
          session.perform { try session.moveClip(clip.id, to: position) }
        }
      }
      .confirmationDialog("Reload the saved session? Unsaved edits will be replaced.", isPresented: $isConfirmingRestore, titleVisibility: .visible) {
        Button("Restore saved session") {
          session.perform { try session.restore() }
        }
      }
      .confirmationDialog("Replace this timeline with the demo? Existing media files will be kept.", isPresented: $isConfirmingDemo, titleVisibility: .visible) {
        Button("Load demo") {
          session.perform { try session.useDemo() }
        }
      }
      .alert("Unable to complete action", isPresented: Binding(
        get: { session.errorMessage != nil },
        set: { if !$0 { session.errorMessage = nil } }
      )) {
        Button("OK", role: .cancel) { session.errorMessage = nil }
      } message: {
        Text(session.errorMessage ?? "")
      }
      .task(id: requestsRecording) {
        guard requestsRecording else { return }
        defer { requestsRecording = false }
        do {
          try await session.startRecording(alignmentOffset: alignmentMilliseconds / 1_000)
        } catch {
          session.perform { throw error }
        }
      }
      .onChange(of: scenePhase) { _, phase in
        switch phase {
        case .background:
          requestsRecording = false
          scrubPosition = nil
        case .active, .inactive:
          break
        @unknown default:
          break
        }
      }
      .onChange(of: timeline.document.duration, initial: true) { _, duration in
        loopStart = timeline.loopRange?.lowerBound ?? min(loopStart, max(0, duration - 0.1))
        loopEnd = timeline.loopRange?.upperBound ?? min(max(0.1, loopEnd), duration)
        scrubPosition = nil
      }
    }

    private var transport: some View {
      Section {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !timeline.isPlaying)) { _ in
          VStack(spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
              Text(scrubPosition ?? timeline.position, format: .number.precision(.fractionLength(2)))
                .font(.system(.largeTitle, design: .monospaced, weight: .medium))

              Text("/ \(timeline.document.duration, specifier: "%.2f") s")
                .foregroundStyle(.secondary)

              Spacer()

              if timeline.isRecording {
                Label(timeline.isPlaying ? "REC" : "ARMED", systemImage: "circle.fill")
                  .font(.caption.bold())
                  .foregroundStyle(.red)
              }
            }

            TrackLanes(document: timeline.document, position: scrubPosition ?? timeline.position)

            Slider(value: Binding(
              get: { scrubPosition ?? timeline.position },
              set: { scrubPosition = $0 }
            ), in: 0...max(0.1, timeline.document.duration)) { isEditing in
              if isEditing {
                scrubPosition = timeline.position
              } else if let position = scrubPosition {
                session.perform { try timeline.seek(to: position) }
                scrubPosition = nil
              }
            }
            .accessibilityLabel("Timeline position")

            if let error = timeline.recordingError {
              Text("Audio error: \(String(describing: error)). Finish the take; its file is retained in Files.")
                .font(.caption)
                .foregroundStyle(.red)
            }
          }
        }

        HStack {
          Button("Rewind", systemImage: "backward.end.fill") {
            session.perform { try timeline.seek(to: timeline.loopRange?.lowerBound ?? 0) }
          }

          Spacer()

          Button(timeline.isPlaying ? "Pause" : "Play", systemImage: timeline.isPlaying ? "pause.fill" : "play.fill") {
            session.perform { try session.togglePlayback() }
          }
          .buttonStyle(.borderedProminent)

          Spacer()
        }

        Picker("Playback rate", selection: Binding(
          get: { timeline.rate },
          set: { rate in session.perform { try timeline.setRate(rate) } }
        )) {
          ForEach([0.5, 0.75, 1, 1.25, 1.5, 2], id: \.self) { rate in
            Text("\(rate, specifier: "%.2g")×").tag(rate)
          }
        }
      } header: {
        Text("Local audio playground")
      } footer: {
        Text("Try recording at 0.75×, seek or loop during the take, then listen at 1×. Clip regions retain their source-to-timeline mapping.")
      }
      .disabled(timeline.document.duration == 0 || requestsRecording)
    }

    private var loop: some View {
      Section("Loop") {
        Toggle("Repeat range", isOn: Binding(
          get: { timeline.loopRange != nil },
          set: { enabled in
            session.perform {
              if enabled {
                let end = min(loopEnd, timeline.document.duration)
                let start = min(loopStart, max(0, end - 0.1))
                try timeline.setLoop(start..<end)
                loopStart = start
                loopEnd = end
              } else {
                try timeline.setLoop(nil)
              }
            }
          }
        ))

        LabeledContent("Start") {
          Text("\(loopStart, specifier: "%.2f") s")
        }

        Slider(value: $loopStart, in: 0...max(0.1, timeline.document.duration))
          .accessibilityLabel("Loop start")
          .disabled(timeline.loopRange != nil)

        LabeledContent("End") {
          Text("\(loopEnd, specifier: "%.2f") s")
        }

        Slider(value: $loopEnd, in: 0...max(0.1, timeline.document.duration))
          .accessibilityLabel("Loop end")
          .disabled(timeline.loopRange != nil)

        if timeline.loopRange != nil {
          Text("Turn Repeat range off to edit its boundaries.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      .disabled(timeline.document.duration < 0.1 || requestsRecording)
    }

    private func trackSection(_ track: AudioTimeline.Track) -> some View {
      Section {
        HStack {
          Button(track.isMuted ? "Unmute" : "Mute", systemImage: track.isMuted ? "speaker.slash" : "speaker.wave.2") {
            session.perform {
              try timeline.setVolume(track.volume, isMuted: !track.isMuted, trackID: track.id)
            }
          }

          Slider(value: Binding(
            get: { Double(timeline.document.tracks.first { $0.id == track.id }?.volume ?? track.volume) },
            set: { value in
              session.perform {
                let isMuted = timeline.document.tracks.first { $0.id == track.id }?.isMuted ?? track.isMuted
                try timeline.setVolume(Float(value), isMuted: isMuted, trackID: track.id)
              }
            }
          ), in: 0...1)
          .accessibilityLabel("\(track.name) volume")
        }

        if track.clips.isEmpty {
          Text("No clips yet. Select this track to record into it.")
            .foregroundStyle(.secondary)
            .font(.callout)
        }

        ForEach(Array(track.clips.enumerated()), id: \.element.id) { index, clip in
          HStack {
            Button { editedClip = clip } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text("Clip \(index + 1)")

                Text("\(clip.position, specifier: "%.2f")–\(clip.end, specifier: "%.2f") s · \(clip.timelineRate, specifier: "%.2g")× mapped")
                  .font(.caption.monospacedDigit())
                  .foregroundStyle(.secondary)
              }
            }
            .buttonStyle(.plain)

            Spacer()

            Menu("Clip actions", systemImage: "ellipsis.circle") {
              Button("Edit placement") { editedClip = clip }

              Button("Remove clip", role: .destructive) {
                session.perform { try session.removeClip(clip.id) }
              }
            }
            .labelStyle(.iconOnly)
          }
          .disabled(timeline.isRecording || requestsRecording)
        }

        Button("Remove track", role: .destructive) {
          session.perform { try session.removeTrack(track.id) }
        }
        .disabled(timeline.isRecording || requestsRecording)
      } header: {
        Text(track.name)
      }
    }

  }

}

private struct TrackLanes: View {

  private let document: AudioTimeline.Document
  private let position: TimeInterval

  init(document: AudioTimeline.Document, position: TimeInterval) {
    self.document = document
    self.position = position
  }

  var body: some View {
    VStack(spacing: 6) {
      ForEach(Array(document.tracks.enumerated()), id: \.element.id) { index, track in
        GeometryReader { geometry in
          ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6)
              .fill(.quaternary)

            ForEach(track.clips) { clip in
              RoundedRectangle(cornerRadius: 4)
                .fill((index.isMultiple(of: 2) ? Color.indigo : .teal).opacity(track.isMuted ? 0.2 : 0.7))
                .frame(width: max(2, geometry.size.width * clip.duration / max(0.1, document.duration)))
                .offset(x: geometry.size.width * clip.position / max(0.1, document.duration))
            }

            Text(track.name)
              .font(.caption2.weight(.semibold))
              .lineLimit(1)
              .padding(.horizontal, 8)

            Rectangle()
              .fill(.red)
              .frame(width: 2)
              .offset(x: geometry.size.width * position / max(0.1, document.duration))
          }
          .clipped()
        }
        .frame(height: 30)
      }
    }
    .accessibilityHidden(true)
  }

}

private struct ClipEditor: View {

  @Environment(\.dismiss) private var dismiss
  @State private var position: TimeInterval
  private let clip: AudioTimeline.Clip
  private let onSave: @MainActor @Sendable (TimeInterval) -> Void

  init(clip: AudioTimeline.Clip, onSave: @escaping @MainActor @Sendable (TimeInterval) -> Void) {
    self.clip = clip
    self.onSave = onSave
    _position = State(initialValue: clip.position)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Placement") {
          Stepper("Timeline start: \(position, specifier: "%.2f") s", value: $position, in: 0...max(3_600, clip.end), step: 0.25)

          LabeledContent("Timeline duration") {
            Text("\(clip.duration, specifier: "%.2f") s")
          }
        }

        Section("Source mapping") {
          LabeledContent("Source start") {
            Text("\(clip.sourceStart, specifier: "%.2f") s")
          }

          LabeledContent("Source duration") {
            Text("\(clip.sourceDuration, specifier: "%.2f") s")
          }

          LabeledContent("Timeline / source") {
            Text("\(clip.timelineRate, specifier: "%.2g")×")
          }

          Text("One source second occupies \(clip.timelineRate, specifier: "%.2g") seconds on the timeline. This preserves alignment when playback speed changes.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      .navigationTitle("Clip placement")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }

        ToolbarItem(placement: .confirmationAction) {
          Button("Apply") {
            onSave(position)
            dismiss()
          }
        }
      }
    }
  }

}

#Preview {
  PlaygroundView()
}
