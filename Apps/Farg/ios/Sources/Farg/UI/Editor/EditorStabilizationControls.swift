//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import FargMedia
import FargStabilization
import SwiftUI

/// Binds Stabilization controls to the currently selected clip only.
///
/// Keeping this boundary outside `EditorLayout` avoids turning a source-derived
/// per-clip effect into another batch-shared binding passed through the entire
/// editor hierarchy.
struct EditorStabilizationBindingView: View {

  @Environment(EditorViewModel.self) private var viewModel

  var body: some View {
    if let clip = viewModel.selectedClip, let source = clip.content?.source {
      let installedSummary = viewModel.preview.stabilizationSummary
      let currentSummary: FargStabilizationPlanSummary? = {
        guard viewModel.preview.isLatestRecipeReady else { return nil }
        guard installedSummary?.sourceID == source.id else { return nil }
        guard installedSummary?.value.requestedSettings == clip.stabilization.settings else {
          return nil
        }
        return installedSummary?.value
      }()
      EditorStabilizationControls(
        stabilization: clip.stabilization,
        source: source,
        summary: currentSummary
      )
    } else {
      ContentUnavailableView(
        "Video Unavailable",
        systemImage: "video.slash",
        description: Text(
          "Stabilization becomes available after this video finishes loading."
        )
      )
    }
  }
}

/// Authors and reports one clip's source-derived stabilization effect.
private struct EditorStabilizationControls: View {

  @Bindable var stabilization: VideoClipStabilization
  let source: VideoSource
  let summary: FargStabilizationPlanSummary?

  private var enablement: Binding<Bool> {
    Binding(
      get: { stabilization.isEnabled },
      set: { isEnabled in
        if isEnabled {
          stabilization.enable(for: source)
        } else {
          stabilization.disable()
        }
      }
    )
  }

  private var strength: Binding<Double> {
    Binding(
      get: { stabilization.settings.strength * 100 },
      set: { percentage in
        var settings = stabilization.settings
        settings.strength = percentage / 100
        stabilization.settings = settings
      }
    )
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center, spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          Text("Stabilization")
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)

          Text("This Video")
            .font(.caption2)
            .foregroundStyle(.secondary)
        }

        Spacer(minLength: 12)

        Toggle("Stabilization", isOn: enablement)
          .labelsHidden()
          .tint(.primary)
          .disabled(stabilization.state == .unavailable)
          .accessibilityIdentifier("stabilization-toggle")
      }

      stateContent
    }
    .animation(.snappy, value: stabilization.state)
  }

  @ViewBuilder
  private var stateContent: some View {
    switch stabilization.state {
    case .unavailable:
      Text(
        "Requires a physical iPhone. VideoToolbox motion estimation isn't available in Simulator."
      )
      .font(.caption)
      .foregroundStyle(.secondary)

    case .idle:
      Text(
        "Analyzes this video's camera path, then applies automatic crop to keep the frame filled."
      )
      .font(.caption)
      .foregroundStyle(.secondary)

    case .analyzing(let progress):
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 8) {
          if let progress {
            ProgressView(value: progress.fractionCompleted)
          } else {
            ProgressView()
          }

          analysisProgressLabel(progress)
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }

        Text("The current Preview stays visible until analysis is complete.")
          .font(.caption)
          .foregroundStyle(.tertiary)
      }
      .accessibilityIdentifier("stabilization-analysis-progress")

    case .ready:
      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          Text("Strength")
            .font(.caption)
            .foregroundStyle(.secondary)

          Spacer(minLength: 12)

          Text(
            stabilization.settings.strength,
            format: .percent.precision(.fractionLength(0))
          )
          .font(.caption)
          .monospacedDigit()
        }

        ThumblessSlider(value: strength, range: 0...100, step: 1)
          .tint(.primary)
          .accessibilityLabel("Stabilization strength")
          .accessibilityValue(
            Text(
              stabilization.settings.strength,
              format: .percent.precision(.fractionLength(0))
            )
          )
          .accessibilityIdentifier("stabilization-strength-slider")

        if stabilization.settings.strength == 0 {
          Text("At 0%, Stabilization is an exact bypass with no automatic crop.")
            .font(.caption)
            .foregroundStyle(.secondary)
        } else if stabilization.isEnabled == false {
          Text("Enable Stabilization to apply this Strength target.")
            .font(.caption)
            .foregroundStyle(.secondary)
        } else if let summary, summary.isCropLimited {
          Text(
            "Applied as low as \(summary.minimumAppliedStrength, format: .percent.precision(.fractionLength(0))) in crop-limited sections. Automatic crop remains within 1.25×.",
            comment:
              "Stabilization status. The variable is the lowest effective Strength percentage used across the video."
          )
          .font(.caption)
          .foregroundStyle(.secondary)
          .accessibilityIdentifier("stabilization-crop-limited-status")
        } else if summary != nil {
          Text(
            "The requested Strength is applied throughout this video. Automatic crop remains within 1.25×."
          )
          .font(.caption)
          .foregroundStyle(.secondary)
        } else {
          Text(
            "Strength is a target. Difficult sections may use less to keep automatic crop within 1.25×."
          )
          .font(.caption)
          .foregroundStyle(.secondary)
        }
      }

    case .failed(let message):
      VStack(alignment: .leading, spacing: 8) {
        Text(message)
          .font(.caption)
          .foregroundStyle(.red)

        Button("Try Again") {
          stabilization.retry(for: source)
        }
        .font(.caption.weight(.semibold))
        .accessibilityIdentifier("stabilization-retry")
      }
    }
  }

  @ViewBuilder
  private func analysisProgressLabel(
    _ progress: StabilizationAssetAnalysisProgress?
  ) -> some View {
    if let progress, let estimatedFrameCount = progress.estimatedFrameCount {
      Text(
        "Analyzing frame \(progress.completedFrameCount) of about \(estimatedFrameCount)"
      )
    } else if let progress {
      Text("Analyzing frame \(progress.completedFrameCount)")
    } else {
      Text("Preparing analysis…")
    }
  }
}
