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
      .background(TimelineStyle.background.ignoresSafeArea())
      .toolbar(.hidden, for: .navigationBar)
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
        guard let value = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: value)
        else { return }

        switch type {
        case .began:
          session?.suspend()
        case .ended:
          break
        @unknown default:
          break
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { notification in
        guard let value = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
          let reason = AVAudioSession.RouteChangeReason(rawValue: value)
        else { return }

        switch reason {
        case .oldDeviceUnavailable:
          session?.suspend()
        case .unknown, .newDeviceAvailable, .categoryChange, .override, .wakeFromSleep,
          .noSuitableRouteForCategory, .routeConfigurationChange:
          break
        @unknown default:
          break
        }
      }
    }
    .tint(TimelineStyle.accent)
    .preferredColorScheme(.dark)
  }

  private struct SessionView: View {

    private enum Panel: String, Identifiable {

      case mix = "Track mix"
      case loop = "Loop range"
      case recording = "Recording settings"

      var id: String { rawValue }

    }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
    @State private var selectedClipID: UUID?
    @State private var panel: Panel?
    @State private var pendingClip: AudioTimeline.Clip?

    private var timeline: AudioTimeline { session.timeline }
    private var isEditingLocked: Bool { timeline.isRecording || requestsRecording }

    init(session: PlaygroundSession) {
      self.session = session
    }

    var body: some View {
      ScrollView {
        VStack(alignment: .leading, spacing: 32) {
          header

          VStack(alignment: .leading, spacing: 16) {
            let layout = dynamicTypeSize.isAccessibilitySize
              ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
              : AnyLayout(HStackLayout())

            layout {
              Text("Timeline")
                .font(.body.weight(.semibold))

              if !dynamicTypeSize.isAccessibilitySize {
                Spacer()
              }

              Text("\(timeline.document.tracks.count) TRACKS")
                .font(.caption.weight(.medium))
                .tracking(2)
                .foregroundStyle(TimelineStyle.secondary)
                .lineLimit(1)
            }

            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !timeline.isPlaying)) { _ in
              TimelineCanvas(
                document: timeline.document,
                position: scrubPosition ?? timeline.position,
                selectedClipID: selectedClipID,
                recordingTrackID: session.recordingTrackID,
                isRecording: timeline.isRecording,
                isEditingLocked: isEditingLocked,
                onSelectClip: { clip in
                  selectedClipID = clip.id
                  editedClip = clip
                },
                onSelectTrack: { id in
                  session.recordingTrackID = id
                  panel = .recording
                },
                onMute: { track in
                  session.perform {
                    try timeline.setVolume(track.volume, isMuted: !track.isMuted, trackID: track.id)
                  }
                }
              )
            }
          }

          transport

          Text(session.status)
            .font(.caption)
            .foregroundStyle(TimelineStyle.secondary)
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, 24)
        .frame(maxWidth: 960)
        .frame(maxWidth: .infinity)
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        toolDock
      }
      .sheet(item: $panel, onDismiss: {
        if let pendingClip {
          self.pendingClip = nil
          editedClip = pendingClip
        }
      }) { panel in
        NavigationStack {
          Group {
            switch panel {
            case .mix:
              mixPanel
            case .loop:
              loopPanel
            case .recording:
              recordingPanel
            }
          }
          .scrollContentBackground(.hidden)
          .background(TimelineStyle.background)
          .navigationTitle(panel.rawValue)
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .confirmationAction) {
              Button("Done") { self.panel = nil }
            }
          }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
      }
      .sheet(item: $editedClip) { clip in
        ClipEditor(clip: clip) { position in
          session.perform { try session.moveClip(clip.id, to: position) }
        } onRemove: {
          session.perform { try session.removeClip(clip.id) }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
      }
      .fileImporter(isPresented: $isImporting, allowedContentTypes: [.audio]) { result in
        session.perform { try session.importAudio(from: result.get()) }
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
      .onChange(of: timeline.document.tracks.flatMap(\.clips).map(\.id), initial: true) { _, ids in
        if !ids.contains(where: { $0 == selectedClipID }) {
          selectedClipID = ids.first
        }
      }
    }

    private var header: some View {
      HStack(alignment: .center, spacing: 16) {
        VStack(alignment: .leading, spacing: 8) {
          Text("LOCAL AUDIO LAB")
            .font(.caption.weight(.medium))
            .tracking(2)
            .foregroundStyle(TimelineStyle.secondary)

          Text("Audio Timeline")
            .font(.title2.weight(.semibold))
        }

        Spacer(minLength: 8)

        Menu {
          Button("Restore saved session", systemImage: "arrow.counterclockwise") {
            isConfirmingRestore = true
          }

          Button("Load 16-second demo", systemImage: "music.note") {
            isConfirmingDemo = true
          }
        } label: {
          Image(systemName: "ellipsis")
            .font(.body.weight(.semibold))
            .frame(width: 48, height: 48)
            .background(TimelineStyle.surface, in: .circle)
        }
        .accessibilityLabel("Session actions")
        .disabled(isEditingLocked)
      }
      .foregroundStyle(TimelineStyle.text)
    }

    private var transport: some View {
      VStack(spacing: 16) {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !timeline.isPlaying)) { _ in
          VStack(spacing: 12) {
            let layout = dynamicTypeSize.isAccessibilitySize
              ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
              : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))

            layout {
              Text(TimelineStyle.time(scrubPosition ?? timeline.position))
                .font(.title2.weight(.medium).monospacedDigit())
                .foregroundStyle(TimelineStyle.text)
                .accessibilityLabel("Current time")

              Text("/ \(TimelineStyle.time(timeline.document.duration))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(TimelineStyle.secondary)

              if !dynamicTypeSize.isAccessibilitySize {
                Spacer()
              }

              if timeline.isRecording {
                Label(timeline.isPlaying ? "REC" : "ARMED", systemImage: "circle.fill")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(TimelineStyle.recording)
              }
            }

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
          }
        }

        HStack(spacing: 24) {
          Button {
            session.perform { try timeline.seek(to: timeline.loopRange?.lowerBound ?? 0) }
          } label: {
            Image(systemName: "backward.end.fill")
              .frame(width: 48, height: 48)
          }
          .accessibilityLabel("Rewind")

          Button {
            session.perform { try session.togglePlayback() }
          } label: {
            Image(systemName: timeline.isPlaying ? "pause.fill" : "play.fill")
              .font(.title2.weight(.semibold))
              .frame(width: 64, height: 64)
              .foregroundStyle(TimelineStyle.background)
              .background(TimelineStyle.accent, in: .circle)
          }
          .accessibilityLabel(timeline.isPlaying ? "Pause" : "Play")

          Menu {
            Picker("Playback rate", selection: Binding(
              get: { timeline.rate },
              set: { rate in session.perform { try timeline.setRate(rate) } }
            )) {
              ForEach([0.5, 0.75, 1, 1.25, 1.5, 2], id: \.self) { rate in
                Text("\(rate, specifier: "%.2g")×").tag(rate)
              }
            }
          } label: {
            Text("\(timeline.rate, specifier: "%.2g")×")
              .font(.body.weight(.medium).monospacedDigit())
              .frame(minWidth: 48, minHeight: 48)
          }
          .accessibilityLabel("Playback rate, \(timeline.rate, specifier: "%.2g") times")
        }
        .buttonStyle(.plain)
        .foregroundStyle(TimelineStyle.text)

        Button {
          panel = .recording
        } label: {
          Label(
            session.recordingTrackID.flatMap { id in
              timeline.document.tracks.first { $0.id == id }?.name
            }.map { "Record into \($0)" } ?? "Choose a recording track",
            systemImage: "mic"
          )
          .font(.caption)
          .foregroundStyle(TimelineStyle.secondary)
          .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .disabled(isEditingLocked)

        if let error = timeline.recordingError {
          let guidance = timeline.isRecording
            ? " Finish the take; its file is retained in Files."
            : ""
          Text("Audio error: \(String(describing: error)).\(guidance)")
            .font(.caption)
            .foregroundStyle(TimelineStyle.recording)
        }
      }
      .disabled(timeline.document.duration == 0 || requestsRecording)
    }

    private var toolDock: some View {
      HStack(spacing: 8) {
        HStack(spacing: 0) {
          Menu {
            Button("Import audio", systemImage: "square.and.arrow.down") {
              isImporting = true
            }

            Button("Add recording track", systemImage: "mic.badge.plus") {
              session.perform { try session.addTrack() }
            }
          } label: {
            dockLabel("Add", symbol: "plus")
          }
          .disabled(isEditingLocked)

          Button { panel = .mix } label: {
            dockLabel("Mix", symbol: "slider.horizontal.3")
          }

          Button { panel = .loop } label: {
            dockLabel("Loop", symbol: "repeat", isActive: timeline.loopRange != nil)
              .foregroundStyle(timeline.loopRange == nil ? TimelineStyle.text : TimelineStyle.accent)
          }
          .disabled(timeline.document.duration < 0.1 || requestsRecording)

          Button {
            if timeline.isRecording {
              session.perform { try session.finishRecording() }
            } else {
              requestsRecording = true
            }
          } label: {
            dockLabel(
              timeline.isRecording ? "Finish" : "Record",
              symbol: timeline.isRecording ? "stop.circle" : "mic",
              isActive: timeline.isRecording
            )
            .foregroundStyle(timeline.isRecording ? TimelineStyle.recording : TimelineStyle.text)
          }
          .accessibilityLabel(timeline.isRecording ? "Finish take" : "Record over audio")
          .disabled(requestsRecording || timeline.document.duration == 0 || session.recordingTrackID == nil)
        }
        .padding(8)
        .background(TimelineStyle.dock, in: .rect(cornerRadius: 24))

        Button {
          session.perform { try session.save() }
        } label: {
          VStack(spacing: 4) {
            Image(systemName: "square.and.arrow.down")
              .font(.body)

            if !dynamicTypeSize.isAccessibilitySize {
              Text("Save")
                .font(.caption)
            }
          }
          .frame(width: 64, height: 64)
          .foregroundStyle(TimelineStyle.accent)
          .background(TimelineStyle.surface, in: .rect(cornerRadius: 16))
        }
        .accessibilityLabel("Save session")
        .disabled(isEditingLocked || !session.hasLoadedSession)
      }
      .buttonStyle(.plain)
      .foregroundStyle(TimelineStyle.text)
      .padding(.horizontal, 16)
      .padding(.top, 12)
      .padding(.bottom, 8)
      .frame(maxWidth: 560)
      .frame(maxWidth: .infinity)
      .background(TimelineStyle.background)
    }

    private func dockLabel(_ title: String, symbol: String, isActive: Bool = false) -> some View {
      VStack(spacing: 8) {
        Image(systemName: symbol)
          .font(.body)

        if !dynamicTypeSize.isAccessibilitySize {
          Text(title)
            .font(.caption)
        }
      }
      .frame(maxWidth: .infinity, minHeight: 48)
      .padding(.vertical, 8)
      .background(isActive ? TimelineStyle.surface : .clear, in: .rect(cornerRadius: 16))
      .contentShape(.rect)
      .accessibilityLabel(title)
    }

    private var mixPanel: some View {
      Form {
        ForEach(timeline.document.tracks) { track in
          Section(track.name) {
            Toggle("Mute", isOn: Binding(
              get: { timeline.document.tracks.first { $0.id == track.id }?.isMuted ?? track.isMuted },
              set: { muted in
                session.perform {
                  try timeline.setVolume(track.volume, isMuted: muted, trackID: track.id)
                }
              }
            ))

            Slider(value: Binding(
              get: { Double(timeline.document.tracks.first { $0.id == track.id }?.volume ?? track.volume) },
              set: { value in
                session.perform {
                  let muted = timeline.document.tracks.first { $0.id == track.id }?.isMuted ?? track.isMuted
                  try timeline.setVolume(Float(value), isMuted: muted, trackID: track.id)
                }
              }
            ), in: 0...1) {
              Text("\(track.name) volume")
            }
            .accessibilityLabel("\(track.name) volume")

            ForEach(Array(track.clips.enumerated()), id: \.element.id) { index, clip in
              Button {
                panel = nil
                selectedClipID = clip.id
                // Open the inspector after the mix presentation is dismissed.
                pendingClip = clip
              } label: {
                LabeledContent("Clip \(index + 1)") {
                  Text("\(clip.position, specifier: "%.2f")–\(clip.end, specifier: "%.2f") s")
                    .monospacedDigit()
                }
              }
              .disabled(isEditingLocked)
            }

            Button("Remove track", role: .destructive) {
              session.perform { try session.removeTrack(track.id) }
            }
            .disabled(isEditingLocked)
          }
        }
      }
    }

    private var loopPanel: some View {
      Form {
        Section {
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

          LabeledContent("Start") { Text("\(loopStart, specifier: "%.2f") s").monospacedDigit() }

          Slider(value: $loopStart, in: 0...max(0.1, timeline.document.duration))
            .accessibilityLabel("Loop start")
            .disabled(timeline.loopRange != nil)

          LabeledContent("End") { Text("\(loopEnd, specifier: "%.2f") s").monospacedDigit() }

          Slider(value: $loopEnd, in: 0...max(0.1, timeline.document.duration))
            .accessibilityLabel("Loop end")
            .disabled(timeline.loopRange != nil)
        } footer: {
          Text("Turn Repeat range off to edit its boundaries. Pause, seek and rate changes remain available during a take.")
        }
      }
      .disabled(timeline.document.duration < 0.1 || requestsRecording)
    }

    private var recordingPanel: some View {
      Form {
        Section {
          Picker("Record into", selection: $session.recordingTrackID) {
            Text("Select a track").tag(UUID?.none)

            ForEach(timeline.document.tracks) { track in
              Text(track.name).tag(Optional(track.id))
            }
          }

          Stepper("Alignment: \(alignmentMilliseconds, specifier: "%.0f") ms", value: $alignmentMilliseconds, in: -500...500, step: 10)
        } footer: {
          Text("Use headphones to keep the reference out of the microphone. Positive alignment places your voice later. Close this panel and tap Record to begin; Finish saves the take.")
        }
      }
      .disabled(isEditingLocked)
    }

  }

}

private struct ClipEditor: View {

  @Environment(\.dismiss) private var dismiss
  @State private var position: TimeInterval
  private let clip: AudioTimeline.Clip
  private let onSave: @MainActor @Sendable (TimeInterval) -> Void
  private let onRemove: @MainActor @Sendable () -> Void

  init(
    clip: AudioTimeline.Clip,
    onSave: @escaping @MainActor @Sendable (TimeInterval) -> Void,
    onRemove: @escaping @MainActor @Sendable () -> Void
  ) {
    self.clip = clip
    self.onSave = onSave
    self.onRemove = onRemove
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
          LabeledContent("Source start") { Text("\(clip.sourceStart, specifier: "%.2f") s") }

          LabeledContent("Source duration") { Text("\(clip.sourceDuration, specifier: "%.2f") s") }

          LabeledContent("Timeline / source") { Text("\(clip.timelineRate, specifier: "%.2g")×") }

          Text("One source second occupies \(clip.timelineRate, specifier: "%.2g") seconds on the timeline.")
            .font(.caption)
            .foregroundStyle(TimelineStyle.secondary)
        }

        Button("Remove clip", role: .destructive) {
          onRemove()
          dismiss()
        }
      }
      .scrollContentBackground(.hidden)
      .background(TimelineStyle.background)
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
