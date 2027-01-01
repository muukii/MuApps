//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Camera
import FargCamera
import FargMedia
import SwiftUI

/// Owns the originals for one camera presentation. Closing without editing
/// releases the batch while any ongoing Photos saves retain their own files.
struct FargCameraView: View {
  let library: LUTLibrary
  let onEdit: @MainActor @Sendable ([VideoClip], LUT.ID?) -> Void
  let onClose: @MainActor @Sendable () -> Void
  let onSaveFailureAfterDismissal: @MainActor (String) -> Void

  @State private var clips: [VideoClip] = []

  var body: some View {
    CameraCaptureView(
      library: library,
      onRecording: { video, colorInfo in
        let clip = await VideoClip.cameraRecording(video, colorInfo: colorInfo)
        clips.append(clip)
      },
      onEdit: { lookID in onEdit(clips, lookID) },
      onClose: onClose,
      onSaveFailureAfterDismissal: onSaveFailureAfterDismissal
    )
  }
}

extension VideoClip {
  static func cameraRecording(_ video: Video, colorInfo: VideoColorInfo) async -> VideoClip {
    let source = VideoSource(cameraRecording: video.file)
    let inferredSourceColorSpace = try? await VideoColorSpaceInference.infer(from: source.asset)
    return VideoClip(
      source: source,
      displayName: Date.now.formatted(date: .abbreviated, time: .standard),
      colorInfo: colorInfo,
      inferredSourceColorSpace: inferredSourceColorSpace,
      lutInputColorSpace: video.profile.videoInputColorSpace
    )
  }
}
