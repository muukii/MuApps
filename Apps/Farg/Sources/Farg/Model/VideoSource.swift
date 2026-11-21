//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

@preconcurrency import AVFoundation
import Camera
import Foundation
import Observation
import StateGraph

/// A video opened from its original Photos or Files storage, or just recorded
/// by Färg's camera.
///
/// Photos sources retain the `AVAsset` supplied by PhotoKit. Files sources keep
/// their security-scoped access alive for exactly as long as the edit/export
/// graph retains this value, so an external-volume movie is never copied into
/// the app container merely to make its URL stable. Camera recordings keep
/// their cached file for the same lifetime.
nonisolated struct VideoSource: Identifiable, Equatable, Sendable {

  /// Identifies where the media bytes remain while Färg reads them.
  enum Origin: Sendable {
    case photoLibrary(localIdentifier: String)
    case securityScopedFile(URL)
    case appOwnedFile(URL)
    case cameraRecording(URL)
  }

  let id: UUID
  let origin: Origin
  let asset: AVAsset

  /// Retains a balanced Files authorization across lazy AVFoundation reads.
  private let fileAccess: SecurityScopedFileAccess?

  /// Keeps a camera recording's cached file until edits and exports finish.
  private let recordingFile: CapturedFile?

  /// Creates a source for an ephemeral input that was already copied by Färg.
  init(appOwnedURL: URL) {
    self.id = UUID()
    self.origin = .appOwnedFile(appOwnedURL)
    self.asset = AVURLAsset(url: appOwnedURL)
    self.fileAccess = nil
    self.recordingFile = nil
  }

  /// Creates a source backed by PhotoKit without exporting its media resource.
  init(photoLibraryAsset: AVAsset, localIdentifier: String) {
    self.id = UUID()
    self.origin = .photoLibrary(localIdentifier: localIdentifier)
    self.asset = photoLibraryAsset
    self.fileAccess = nil
    self.recordingFile = nil
  }

  /// Opens one user-selected Files URL in place for the current edit session.
  init(
    securityScopedURL: URL,
    logContext: VideoImportLogContext
  ) throws {
    let access = try SecurityScopedFileAccess(
      url: securityScopedURL,
      logContext: logContext
    )
    self.id = UUID()
    self.origin = .securityScopedFile(securityScopedURL)
    self.asset = AVURLAsset(url: securityScopedURL)
    self.fileAccess = access
    self.recordingFile = nil
  }

  /// Creates a source for a movie Färg's camera just recorded.
  init(cameraRecording file: CapturedFile) {
    self.id = UUID()
    self.origin = .cameraRecording(file.url)
    self.asset = AVURLAsset(url: file.url)
    self.fileAccess = nil
    self.recordingFile = file
  }

  static func == (lhs: VideoSource, rhs: VideoSource) -> Bool {
    lhs.id == rhs.id
  }

  @concurrent
  func loadThumbnail(size: CGSize) async throws -> CGImage {

    let generator = AVAssetImageGenerator(
      asset: asset
    )

    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(
      width: 216,
      height: 156
    )

    generator.dynamicRangePolicy = .forceSDR

    let result = try await generator.image(
      at: CMTime(seconds: 0.1, preferredTimescale: 600)
    )

    return result.image
  }
}

/// The source-specific values consumed by the editor's render plan.
///
/// This is deliberately a value snapshot. It lets a ``GraphComputed`` rule
/// depend on a clip without capturing the main-actor model or its loading
/// task, and it excludes high-frequency import progress.
nonisolated struct VideoClipRenderInput: Equatable, Sendable {

  /// The clip identity used to distinguish source changes from adjustments.
  let clipID: UUID

  /// Resolved media source, or `nil` while the clip is queued/loading.
  let source: VideoSource?

  /// Color metadata published atomically with the source.
  let colorInfo: VideoColorInfo?

  /// User-authored source interpretation for LUT evaluation.
  let lutInputColorSpace: ColorSpaceDescriptor?

  /// Whether this clip has stabilization enabled.
  let stabilizationIsEnabled: Bool

  /// The source-matched analysis and authored settings, when renderable.
  let stabilizationConfiguration: VideoClipStabilization.RenderConfiguration?

  /// The invalidation token for prepared stabilization rendering.
  let stabilizationRenderRevision: UInt
}

/// A stateful movie in the editor's ordered video collection.
///
/// A clip receives its stable identity as soon as the user commits a picker
/// selection. It then owns the complete transition from queued resolution to a
/// renderable source. Color metadata belongs to the clip rather than the shared
/// edit recipe because a batch may mix SDR, Display-P3, and HDR sources.
@MainActor
final class VideoClip: GraphObject, Identifiable {

  /// Source-specific values that become valid atomically after loading.
  nonisolated struct Content: Equatable, Sendable {
    let source: VideoSource
    let displayName: String
    let colorInfo: VideoColorInfo

    /// Exact source encoding inferred from recognized movie-track metadata.
    ///
    /// This is diagnostic evidence rather than an authored choice. `nil`
    /// means the metadata did not prove a catalog color space, not that the
    /// pixels are known to be Rec.709.
    let inferredSourceColorSpace: ColorSpaceDescriptor?

    init(
      source: VideoSource,
      displayName: String,
      colorInfo: VideoColorInfo,
      inferredSourceColorSpace: ColorSpaceDescriptor? = nil
    ) {
      self.source = source
      self.displayName = displayName
      self.colorInfo = colorInfo
      self.inferredSourceColorSpace = inferredSourceColorSpace
    }
  }

  /// The mutually exclusive phases of one clip's import lifecycle.
  nonisolated enum State {
    /// The clip has a loading operation but sequential import has not started it.
    case queued
    /// Färg is resolving and inspecting the selected movie.
    case loading
    /// The movie is ready for preview and export.
    case ready(Content)
    /// The selected movie could not be prepared.
    case failed(message: String)
  }

  /// Resolves one selected Photos or Files item into renderable clip content.
  typealias LoadingOperation = @MainActor () async throws -> Content

  let id: UUID

  /// The identity-stable owner of this clip's stabilization settings and analysis.
  let stabilization: VideoClipStabilization

  /// User-authored source interpretation for LUT evaluation.
  ///
  /// This remains clip-specific because one editor batch may mix cameras and
  /// Log encodings while sharing its creative LUT and adjustment controls.
  /// `nil` preserves the movie's recorded color-management path.
  @GraphStored var lutInputColorSpace: ColorSpaceDescriptor?

  @GraphStored private(set) var state: State

  /// The graph node used by ``EditorViewModel`` to derive its render plan.
  @GraphComputed var renderInput: VideoClipRenderInput

  @ObservationIgnored
  private var loadingOperation: LoadingOperation?

  /// The renderable content, or `nil` until loading succeeds.
  var content: Content? {
    guard case .ready(let content) = state else { return nil }
    return content
  }

  /// Whether this clip is queued or actively loading.
  var isPreparing: Bool {
    switch state {
    case .queued, .loading:
      true
    case .ready, .failed:
      false
    }
  }

  /// Whether preview and export can consume this clip.
  var isReady: Bool {
    content != nil
  }

  /// The user-presentable reason loading failed, when available.
  var failureMessage: String? {
    guard case .failed(let message) = state else { return nil }
    return message
  }

  init(
    source: VideoSource,
    displayName: String,
    colorInfo: VideoColorInfo,
    inferredSourceColorSpace: ColorSpaceDescriptor? = nil,
    lutInputColorSpace: ColorSpaceDescriptor? = nil,
    stabilization: VideoClipStabilization = VideoClipStabilization()
  ) {
    self.id = source.id
    self.stabilization = stabilization
    self.lutInputColorSpace = lutInputColorSpace
    self.state = .ready(
      Content(
        source: source,
        displayName: displayName,
        colorInfo: colorInfo,
        inferredSourceColorSpace: inferredSourceColorSpace
      )
    )
    let stabilizationNodes = stabilization.renderGraphNodes
    self.$renderInput = Self.makeRenderInputNode(
      clipID: id,
      state: $state,
      lutInputColorSpace: $lutInputColorSpace,
      stabilizationNodes: stabilizationNodes
    )
  }

  /// Creates a queued clip whose source will be resolved on demand.
  init(
    id: UUID = UUID(),
    lutInputColorSpace: ColorSpaceDescriptor? = nil,
    stabilization: VideoClipStabilization = VideoClipStabilization(),
    loadingOperation: @escaping LoadingOperation
  ) {
    self.id = id
    self.stabilization = stabilization
    self.lutInputColorSpace = lutInputColorSpace
    self.state = .queued
    self.loadingOperation = loadingOperation
    let stabilizationNodes = stabilization.renderGraphNodes
    self.$renderInput = Self.makeRenderInputNode(
      clipID: id,
      state: $state,
      lutInputColorSpace: $lutInputColorSpace,
      stabilizationNodes: stabilizationNodes
    )
  }

  /// Exposes the computed node without exposing a mutable graph property.
  var renderInputNode: Computed<VideoClipRenderInput> {
    $renderInput
  }

  /// The stable authored Video Input node observed by retained Editor cells.
  ///
  /// Exposing the node keeps observation attached to this clip even when a
  /// navigation container retains a cell's view value across parent updates.
  var lutInputColorSpaceNode: Stored<ColorSpaceDescriptor?> {
    $lutInputColorSpace
  }

  /// Runs this clip's pending operation and publishes one atomic ready value.
  func load() async throws {
    guard let loadingOperation else {
      return
    }
    guard case .queued = state else {
      return
    }

    state = .loading

    do {
      let content = try await loadingOperation()
      try Task.checkCancellation()
      state = .ready(content)
      self.loadingOperation = nil
    } catch is CancellationError {
      state = .queued
      throw CancellationError()
    } catch {
      state = .failed(message: error.localizedDescription)
      self.loadingOperation = nil
      throw error
    }
  }

  private nonisolated static func makeRenderInputNode(
    clipID: UUID,
    state: Stored<State>,
    lutInputColorSpace: Stored<ColorSpaceDescriptor?>,
    stabilizationNodes: (
      isEnabled: Stored<Bool>,
      configuration: Stored<VideoClipStabilization.RenderConfiguration?>,
      revision: Stored<UInt>
    )
  ) -> Computed<VideoClipRenderInput> {
    return .init(name: "renderInput") {
      [
        state, lutInputColorSpace,
        stabilizationIsEnabled = stabilizationNodes.isEnabled,
        stabilizationConfiguration = stabilizationNodes.configuration,
        stabilizationRenderRevision = stabilizationNodes.revision
      ] _ in
      let content: Content?
      switch state.wrappedValue {
      case .ready(let readyContent):
        content = readyContent
      case .queued, .loading, .failed:
        content = nil
      }
      return VideoClipRenderInput(
        clipID: clipID,
        source: content?.source,
        colorInfo: content?.colorInfo,
        lutInputColorSpace: lutInputColorSpace.wrappedValue,
        stabilizationIsEnabled: stabilizationIsEnabled.wrappedValue,
        stabilizationConfiguration: stabilizationConfiguration.wrappedValue,
        stabilizationRenderRevision: stabilizationRenderRevision.wrappedValue
      )
    }
  }
}

/// Holds one balanced security-scope claim for a Files-backed movie.
///
/// AVFoundation reads movie samples lazily, including after preview setup has
/// returned. Releasing the scope at the picker callback would therefore make a
/// valid external-drive URL fail later during playback or background export.
private nonisolated final class SecurityScopedFileAccess: @unchecked Sendable {

  let url: URL
  let logContext: VideoImportLogContext

  init(
    url: URL,
    logContext: VideoImportLogContext
  ) throws {
    guard url.startAccessingSecurityScopedResource() else {
      let error = VideoSourceAccessError.accessDenied(
        fileName: url.lastPathComponent
      )
      VideoImportDiagnostics.log(
        error: error,
        stage: "startSecurityScope",
        context: logContext
      )
      throw error
    }
    self.url = url
    self.logContext = logContext
    VideoImportDiagnostics.securityScopeStarted(logContext)
  }

  deinit {
    url.stopAccessingSecurityScopedResource()
    VideoImportDiagnostics.securityScopeEnded(logContext)
  }
}

/// Failures establishing durable access to a user-selected source movie.
private nonisolated enum VideoSourceAccessError: LocalizedError, Sendable {
  case accessDenied(fileName: String)

  var errorDescription: String? {
    switch self {
    case .accessDenied(let fileName):
      return "Färg couldn't access “\(fileName)” in Files."
    }
  }
}
