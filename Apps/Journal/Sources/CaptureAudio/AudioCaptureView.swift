import Microphone
import SwiftUI

/// A self-contained ambient-sound capture surface backed by `swiftui-microphone`:
/// a record/stop control, a live elapsed timer, and an input-level meter.
/// Emits the finished recording through `onFinish`.
public struct AudioCaptureView: View {

  @State private var permissionDenied = false
  @State private var copyErrorMessage: String?

  private let onFinish: @MainActor @Sendable (AudioRecording) -> Void

  public init(onFinish: @escaping @MainActor @Sendable (AudioRecording) -> Void) {
    self.onFinish = onFinish
  }

  public var body: some View {
    Microphone(
      format: .aac(),
      meteringInterval: AmbientAudioRecorder.sampleInterval,
      interruptionBehavior: .cancel,
      enablesInputSelection: true
    ) { mic in
      let isRecording: Bool = switch mic.status {
      case .recording: true
      case .idle, .requestingPermission, .accessDenied, .failed: false
      }
      let canSelectRoute: Bool = switch mic.status {
      case .idle, .accessDenied, .failed: true
      case .requestingPermission, .recording: false
      }
      let statusErrorMessage: String? = switch mic.status {
      case .failed(let message): message
      case .idle, .requestingPermission, .recording, .accessDenied: nil
      }

      VStack(spacing: 40) {
        Spacer()

        AudioRecordingDurationLabel(meter: mic.meter)

        AudioRecordingWaveformMeter(
          meter: mic.meter,
          isRecording: isRecording
        )
        .frame(height: 64)
        .padding(.horizontal, 32)

        #if os(iOS)
          AudioInputSelector(
            inputs: mic.availableInputs,
            selection: mic.inputSelection,
            resolvedInputName: mic.resolvedInput?.name
              ?? String(localized: "Automatic"),
            isEnabled: canSelectRoute && mic.availableInputs.isEmpty == false,
            onSelect: { mic.selectInput($0) }
          )
          .padding(.horizontal, 32)

          if mic.availableChannelModes.count > 1 {
            AudioChannelModePicker(
              modes: mic.availableChannelModes,
              selection: mic.channelMode,
              isEnabled: canSelectRoute,
              onSelect: { mic.selectChannelMode($0) }
            )
            .padding(.horizontal, 32)
          }
        #endif

        Spacer()

        Button {
          switch mic.status {
          case .recording:
            mic.stopRecording()
          case .accessDenied:
            permissionDenied = true
            mic.startRecording()
          case .idle, .failed:
            mic.startRecording()
          case .requestingPermission:
            break
          }
        } label: {
          ZStack {
            Circle()
              .strokeBorder(.secondary, lineWidth: 4)
              .frame(width: 84, height: 84)
            RoundedRectangle(cornerRadius: isRecording ? 6 : 32)
              .fill(.red)
              .frame(
                width: isRecording ? 34 : 64,
                height: isRecording ? 34 : 64
              )
          }
        }
        .buttonStyle(.plain)
        .disabled(
          {
            switch mic.status {
            case .requestingPermission: true
            case .idle, .recording, .accessDenied, .failed: false
            }
          }()
        )
        .animation(.smooth, value: isRecording)
        .accessibilityLabel(isRecording ? "Stop recording" : "Start recording")
        .padding(.bottom, 40)

        if let errorMessage = copyErrorMessage ?? statusErrorMessage {
          Text(errorMessage)
            .font(.footnote)
            .foregroundStyle(.red)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .onChange(of: mic.status) { _, next in
        switch next {
        case .accessDenied:
          permissionDenied = true
        case .recording:
          copyErrorMessage = nil
        case .idle, .requestingPermission, .failed:
          break
        }
      }
    }
    .onAudioCapture { recording in
      let destinationURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("ambient-\(UUID().uuidString)")
        .appendingPathExtension("m4a")

      do {
        do {
          try FileManager.default.moveItem(at: recording.url, to: destinationURL)
        } catch {
          try FileManager.default.copyItem(at: recording.url, to: destinationURL)
        }
      } catch {
        copyErrorMessage = "Couldn't save recording: \(error.localizedDescription)"
        return
      }

      let waveform: AudioWaveform? =
        recording.meterSamples.isEmpty
        ? nil
        : AudioWaveform(
          normalizedLevels: recording.meterSamples.map(\.normalizedLevel),
          sampleInterval: AmbientAudioRecorder.sampleInterval
        )

      copyErrorMessage = nil
      onFinish(
        AudioRecording(
          fileURL: destinationURL,
          duration: recording.duration,
          waveform: waveform
        )
      )
    }
    .alert("Microphone Access Needed", isPresented: $permissionDenied) {
      Button("OK", role: .cancel) {}
    } message: {
      Text("Enable microphone access in Settings to record ambient sound.")
    }
  }
}

/// Isolates the high-frequency duration observation from the capture surface.
private struct AudioRecordingDurationLabel: View {
  let meter: MicrophoneMeter

  var body: some View {
    Text(Self.formatted(meter.duration))
      .font(.system(size: 56, weight: .light, design: .rounded))
      .monospacedDigit()
      .contentTransition(.numericText())
  }

  private static func formatted(_ duration: TimeInterval) -> String {
    let total = Int(duration)
    return String(format: "%02d:%02d", total / 60, total % 60)
  }
}

#if os(iOS)
  /// Stateless microphone selector. `Microphone` owns route state; this view only
  /// renders narrow values and sends the user's next transient selection upward.
  private struct AudioInputSelector: View {
    let inputs: [MicrophoneInput]
    let selection: MicrophoneInputSelection
    let resolvedInputName: String
    let isEnabled: Bool
    let onSelect: @MainActor @Sendable (MicrophoneInputSelection) -> Void

    var body: some View {
      Menu {
        Picker(
          "Microphone",
          selection: Binding(
            get: { selection },
            set: { onSelect($0) }
          )
        ) {
          Text("Automatic")
            .tag(MicrophoneInputSelection.automatic)

          ForEach(inputs) { input in
            Text(verbatim: input.name)
              .tag(MicrophoneInputSelection.input(id: input.id))
          }
        }
      } label: {
        HStack(spacing: 12) {
          Image(systemName: "mic")
            .imageScale(.large)

          VStack(alignment: .leading, spacing: 2) {
            Text("Microphone")
              .font(.caption)
              .foregroundStyle(.secondary)
            Text(verbatim: resolvedInputName)
              .font(.body)
              .foregroundStyle(.primary)
              .lineLimit(1)
          }

          Spacer(minLength: 8)

          Image(systemName: "chevron.up.chevron.down")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
        }
        .contentShape(.rect)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
      }
      .buttonStyle(.plain)
      .disabled(isEnabled == false)
      .accessibilityLabel("Microphone")
      .accessibilityValue(Text(verbatim: resolvedInputName))
    }
  }

  /// Stateless channel-layout selector shown only when the resolved microphone
  /// can record stereo.
  private struct AudioChannelModePicker: View {
    let modes: [MicrophoneChannelMode]
    let selection: MicrophoneChannelMode
    let isEnabled: Bool
    let onSelect: @MainActor @Sendable (MicrophoneChannelMode) -> Void

    var body: some View {
      Picker(
        "Channels",
        selection: Binding(
          get: { selection },
          set: { onSelect($0) }
        )
      ) {
        ForEach(modes, id: \.self) { mode in
          Text(mode.displayName)
            .tag(mode)
        }
      }
      .pickerStyle(.segmented)
      .disabled(isEnabled == false)
      .accessibilityLabel("Channels")
      .accessibilityValue(Text(selection.displayName))
    }
  }
#endif

// MARK: - Waveform Meter

/// Isolates high-frequency meter observation from unrelated controls.
private struct AudioRecordingWaveformMeter: View {
  let meter: MicrophoneMeter
  let isRecording: Bool

  @State private var liveMeter = LiveAudioMeterSnapshot.resting(
    sampleCount: AmbientAudioRecorder.sampleCount
  )

  var body: some View {
    WaveformMeter(
      samples: liveMeter.renderingSamples,
      visibleBarCount: liveMeter.samples.count,
      newestSampleDate: liveMeter.newestSampleDate,
      sampleInterval: AmbientAudioRecorder.sampleInterval,
      isActive: isRecording
    )
    .onChange(of: meter.latestSample) { _, sample in
      if let sample {
        liveMeter = liveMeter.appending(sample.normalizedLevel, at: sample.date)
      }
    }
    .onChange(of: isRecording) { _, recording in
      if recording == false {
        liveMeter = .resting(sampleCount: AmbientAudioRecorder.sampleCount)
      }
    }
  }
}

/// A time-based scrolling waveform whose bars are drawn in one Canvas pass.
///
/// Recorder measurements remain at 20 Hz. The animation timeline interpolates
/// their horizontal position at the display cadence, so each measured bar moves
/// exactly one slot before the next value enters from the trailing edge.
private struct WaveformMeter: View {
  let samples: [Float]
  let visibleBarCount: Int
  let newestSampleDate: Date?
  let sampleInterval: TimeInterval
  let isActive: Bool

  private let barSpacing: CGFloat = 3
  private let minBarHeight: CGFloat = 4

  var body: some View {
    TimelineView(.animation(paused: isActive == false)) { timeline in
      Canvas { context, size in
        let phase = LiveWaveformCanvasLayout.scrollPhase(
          at: timeline.date,
          newestSampleDate: newestSampleDate,
          sampleInterval: sampleInterval
        )
        let layout = LiveWaveformCanvasLayout(
          size: size,
          visibleBarCount: visibleBarCount,
          phase: phase,
          barSpacing: barSpacing,
          minimumBarHeight: minBarHeight
        )
        var bars = Path()
        for (index, sample) in samples.enumerated() {
          let rect = layout.barRect(for: sample, at: index)
          let cornerRadius = min(rect.width, rect.height) / 2
          bars.addRoundedRect(
            in: rect,
            cornerSize: CGSize(width: cornerRadius, height: cornerRadius)
          )
        }

        context.clip(to: Path(CGRect(origin: .zero, size: size)))
        context.fill(bars, with: .style(.tint))
      }
    }
    .opacity(isActive ? 1 : 0.3)
    .animation(.smooth, value: isActive)
  }
}

// MARK: - Formatting Helpers

extension MicrophoneChannelMode {
  fileprivate var displayName: String {
    switch self {
    case .mono:
      return String(localized: "Mono")
    case .stereoFront:
      return String(localized: "Stereo · Front")
    case .stereoBack:
      return String(localized: "Stereo · Back")
    }
  }
}

#Preview {
  AudioCaptureView { recording in
    print("finished:", recording.fileURL, recording.duration)
  }
  .frame(height: 400)
  .frame(maxHeight: .infinity)
}
