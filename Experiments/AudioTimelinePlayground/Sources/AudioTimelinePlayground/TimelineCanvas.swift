import AudioTimeline
import AVFAudio
import Foundation
import SwiftUI

enum TimelineStyle {

  static let background = Color(red: 32 / 255, green: 30 / 255, blue: 37 / 255)
  static let surface = Color(red: 41 / 255, green: 38 / 255, blue: 48 / 255)
  static let dock = Color(red: 21 / 255, green: 19 / 255, blue: 25 / 255)
  static let accent = Color(red: 208 / 255, green: 179 / 255, blue: 255 / 255)
  static let selectedClip = Color(red: 87 / 255, green: 59 / 255, blue: 128 / 255)
  static let clip = Color(red: 65 / 255, green: 56 / 255, blue: 79 / 255)
  static let text = Color(red: 248 / 255, green: 244 / 255, blue: 252 / 255)
  static let secondary = Color(red: 190 / 255, green: 181 / 255, blue: 200 / 255)
  static let rule = Color(red: 70 / 255, green: 64 / 255, blue: 78 / 255)
  static let recording = Color(red: 255 / 255, green: 107 / 255, blue: 122 / 255)

  static func time(_ seconds: TimeInterval) -> String {
    String(format: "%02d:%05.2f", Int(max(0, seconds)) / 60, max(0, seconds).truncatingRemainder(dividingBy: 60))
  }

}

struct TimelineCanvas: View {

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ScaledMetric(relativeTo: .body) private var laneHeight = 80.0
  private let document: AudioTimeline.Document
  private let position: TimeInterval
  private let selectedClipID: UUID?
  private let recordingTrackID: UUID?
  private let isRecording: Bool
  private let isEditingLocked: Bool
  private let onSelectClip: @MainActor (AudioTimeline.Clip) -> Void
  private let onSelectTrack: @MainActor (UUID) -> Void
  private let onMute: @MainActor (AudioTimeline.Track) -> Void

  init(
    document: AudioTimeline.Document,
    position: TimeInterval,
    selectedClipID: UUID?,
    recordingTrackID: UUID?,
    isRecording: Bool,
    isEditingLocked: Bool,
    onSelectClip: @escaping @MainActor (AudioTimeline.Clip) -> Void,
    onSelectTrack: @escaping @MainActor (UUID) -> Void,
    onMute: @escaping @MainActor (AudioTimeline.Track) -> Void
  ) {
    self.document = document
    self.position = position
    self.selectedClipID = selectedClipID
    self.recordingTrackID = recordingTrackID
    self.isRecording = isRecording
    self.isEditingLocked = isEditingLocked
    self.onSelectClip = onSelectClip
    self.onSelectTrack = onSelectTrack
    self.onMute = onMute
  }

  var body: some View {
    VStack(spacing: 16) {
      ruler

      VStack(spacing: 24) {
        ForEach(document.tracks) { track in
          VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
              Image(systemName: track.id == recordingTrackID ? "mic" : "waveform")
                .foregroundStyle(TimelineStyle.secondary)

              Text(track.name)
                .lineLimit(1)

              if track.id == recordingTrackID {
                Text(isRecording ? "REC" : "INPUT")
                  .font(.caption.weight(.medium))
                  .foregroundStyle(isRecording ? TimelineStyle.recording : TimelineStyle.accent)
              }

              Spacer(minLength: 0)

              Button {
                onMute(track)
              } label: {
                Image(systemName: track.isMuted ? "speaker.slash" : "speaker.wave.2")
                  .frame(width: 44, height: 44)
                  .foregroundStyle(track.isMuted ? TimelineStyle.accent : TimelineStyle.secondary)
              }
              .accessibilityLabel("\(track.isMuted ? "Unmute" : "Mute") \(track.name)")
              .buttonStyle(.plain)
            }
            .font(.caption)
            .foregroundStyle(TimelineStyle.text)

            lane(track)
          }
        }

        if document.tracks.isEmpty {
          ContentUnavailableView("Your timeline is empty", systemImage: "waveform", description: Text("Use Add to import audio or create a recording track."))
        }
      }
      .background {
        GeometryReader { geometry in
          HStack(spacing: 0) {
            ForEach(0..<4) { _ in
              Rectangle()
                .fill(TimelineStyle.rule.opacity(0.4))
                .frame(width: 1)

              Spacer(minLength: 0)
            }

            Rectangle()
              .fill(TimelineStyle.rule.opacity(0.4))
              .frame(width: 1)
          }
          .frame(width: geometry.size.width, height: geometry.size.height)
        }
      }
    }
    .overlay(alignment: .topLeading) {
      GeometryReader { geometry in
        let x = geometry.size.width * min(1, max(0, position / max(0.1, document.duration)))

        Rectangle()
          .fill(TimelineStyle.accent)
          .frame(width: 1)
          .offset(x: min(geometry.size.width - 1, x))

        UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4)
          .fill(TimelineStyle.accent)
          .frame(width: 8, height: 12)
          .offset(x: min(geometry.size.width - 8, max(0, x - 4)))
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
    .animation(reduceMotion ? nil : .snappy, value: selectedClipID)
    .sensoryFeedback(.selection, trigger: selectedClipID)
  }

  private var ruler: some View {
    HStack(spacing: 0) {
      ForEach(0..<5) { index in
        if index > 0 {
          Spacer(minLength: 0)
        }

        Text(document.duration * Double(index) / 4, format: .number.precision(.fractionLength(0...1)))
          .font(.caption.monospacedDigit())
          .foregroundStyle(TimelineStyle.secondary)
      }
    }
    .padding(.bottom, 8)
    .accessibilityLabel("Timeline ruler, zero to \(document.duration, specifier: "%.2f") seconds")
  }

  private func lane(_ track: AudioTimeline.Track) -> some View {
    GeometryReader { geometry in
      ZStack(alignment: .leading) {
        RoundedRectangle(cornerRadius: 16)
          .fill(TimelineStyle.surface.opacity(0.6))

        if track.clips.isEmpty {
          Button {
            onSelectTrack(track.id)
          } label: {
            HStack(spacing: 8) {
              Image(systemName: "mic.badge.plus")

              Text(isRecording && track.id == recordingTrackID ? "Capturing your take…" : "Tap to set up a take")
            }
            .font(.caption)
            .foregroundStyle(TimelineStyle.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .overlay {
            RoundedRectangle(cornerRadius: 16)
              .strokeBorder(TimelineStyle.rule, style: .init(lineWidth: 1, dash: [4, 4]))
              .allowsHitTesting(false)
          }
          .disabled(isEditingLocked)
          .accessibilityLabel("Recording settings for \(track.name)")
        }

        ForEach(Array(track.clips.enumerated()), id: \.element.id) { index, clip in
          let width = max(2, geometry.size.width * clip.duration / max(0.1, document.duration))

          Button {
            onSelectClip(clip)
          } label: {
            ClipSurface(
              clip: clip,
              title: track.clips.count == 1 ? track.name : "Clip \(index + 1)",
              isSelected: clip.id == selectedClipID,
              isMuted: track.isMuted
            )
            .frame(width: width)
            .frame(minWidth: 44, alignment: .leading)
            .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .frame(height: laneHeight)
          .offset(x: geometry.size.width * clip.position / max(0.1, document.duration))
          .disabled(isEditingLocked)
          .accessibilityLabel("\(track.name), clip \(index + 1), \(clip.position, specifier: "%.2f") to \(clip.end, specifier: "%.2f") seconds. Edit placement.")
          .accessibilityAddTraits(clip.id == selectedClipID ? .isSelected : [])
        }
      }
      .clipShape(.rect(cornerRadius: 16))
    }
    .frame(height: laneHeight)
  }

  private struct ClipSurface: View {

    @State private var peaks: [Float] = []
    private let clip: AudioTimeline.Clip
    private let title: String
    private let isSelected: Bool
    private let isMuted: Bool

    init(clip: AudioTimeline.Clip, title: String, isSelected: Bool, isMuted: Bool) {
      self.clip = clip
      self.title = title
      self.isSelected = isSelected
      self.isMuted = isMuted
    }

    var body: some View {
      ZStack(alignment: .topLeading) {
        RoundedRectangle(cornerRadius: 16)
          .fill(isSelected ? TimelineStyle.selectedClip : TimelineStyle.clip)

        Canvas { context, size in
          let maximum = max(0.001, peaks.max() ?? 0)
          let count = max(1, Int(size.width / 4))
          for index in 0..<count {
            guard !peaks.isEmpty else { break }
            let sample = peaks[min(peaks.count - 1, index * peaks.count / count)]
            let height = max(1, CGFloat(sample / maximum) * size.height)
            let rect = CGRect(x: CGFloat(index) * 4, y: (size.height - height) / 2, width: 2, height: height)
            context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(TimelineStyle.accent.opacity(0.45)))
          }
        }
        .padding(.horizontal, 12)
        .padding(.top, 32)
        .padding(.bottom, 12)
        .accessibilityHidden(true)

        HStack(spacing: 8) {
          Image(systemName: "waveform")

          Text(title)
            .lineLimit(1)
        }
        .font(.body.weight(.medium))
        .foregroundStyle(TimelineStyle.text)
        .padding(12)
      }
      .opacity(isMuted ? 0.4 : 1)
      .overlay {
        RoundedRectangle(cornerRadius: 16)
          .strokeBorder(isSelected ? TimelineStyle.accent : .clear, lineWidth: 2)
      }
      .task(id: clip.url) {
        peaks = await Self.readPeaks(for: clip)
      }
    }

    @concurrent
    private static func readPeaks(for clip: AudioTimeline.Clip) async -> [Float] {
      do {
        let file = try AVAudioFile(forReading: clip.url, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard file.length > 0,
          let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1_024)
        else {
          return []
        }
        var peaks: [Float] = []
        // Sample small windows across the source range, not the entire file, off the UI executor.
        for index in 0..<128 {
          guard !Task.isCancelled else { return [] }
          let time = clip.sourceStart + clip.sourceDuration * (Double(index) + 0.5) / 128
          file.framePosition = min(file.length - 1, AVAudioFramePosition(time * file.processingFormat.sampleRate))
          try file.read(into: buffer, frameCount: AVAudioFrameCount(min(1_024, file.length - file.framePosition)))
          var peak: Float = 0
          if let channels = buffer.floatChannelData {
            for channel in 0..<Int(buffer.format.channelCount) {
              for frame in 0..<Int(buffer.frameLength) {
                peak = max(peak, abs(channels[channel][frame]))
              }
            }
          }
          peaks.append(peak)
        }
        return peaks
      } catch {
        // A missing preview must not interfere with the transport's own file-error handling.
        return []
      }
    }

  }

}
