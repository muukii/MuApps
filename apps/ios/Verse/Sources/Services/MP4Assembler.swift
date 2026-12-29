import AVFoundation

/// Combines separate video and audio tracks without changing their encoded samples.
@MainActor
enum MP4Assembler {

  enum AssemblyError: LocalizedError {
    case missingTrack
    case exportUnavailable

    var errorDescription: String? {
      switch self {
      case .missingTrack:
        return "The downloaded media is missing its video or audio track."
      case .exportUnavailable:
        return "The downloaded tracks cannot be saved together as MP4."
      }
    }
  }

  /// The destination must be new. Failed or cancelled exports remove their partial output.
  static func assemble(video: URL, audio: URL, output: URL) async throws {
    try Task.checkCancellation()
    guard !FileManager.default.fileExists(atPath: output.path) else {
      throw CocoaError(.fileWriteFileExists)
    }
    let videoAsset = AVURLAsset(url: video)
    let audioAsset = AVURLAsset(url: audio)
    guard let videoTrack = try await videoAsset.loadTracks(withMediaType: .video).first,
      let audioTrack = try await audioAsset.loadTracks(withMediaType: .audio).first
    else {
      throw AssemblyError.missingTrack
    }

    let composition = AVMutableComposition()
    guard let composedVideo = composition.addMutableTrack(
      withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid
    ), let composedAudio = composition.addMutableTrack(
      withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid
    ) else {
      throw AssemblyError.missingTrack
    }

    let videoRange = try boundedRange(try await videoTrack.load(.timeRange), file: video)
    let audioRange = try boundedRange(try await audioTrack.load(.timeRange), file: audio)
    try composedVideo.insertTimeRange(videoRange, of: videoTrack, at: .zero)
    composedVideo.preferredTransform = try await videoTrack.load(.preferredTransform)
    // AAC padding may extend past the video; keep the full video and trim only that tail.
    try composedAudio.insertTimeRange(
      CMTimeRange(start: audioRange.start, duration: CMTimeMinimum(audioRange.duration, videoRange.duration)),
      of: audioTrack,
      at: .zero
    )

    guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
      throw AssemblyError.exportUnavailable
    }
    try Task.checkCancellation()
    do {
      // The async export inherits task cancellation, including background-task expiration.
      try await exporter.export(to: output, as: .mp4)
      try Task.checkCancellation()
    } catch {
      try? FileManager.default.removeItem(at: output)
      throw error
    }
  }

  /// AVFoundation can count a fragmented MP4's declared duration again when it
  /// reads its fragments. Bound the edit to the movie header to avoid extending
  /// the last frame; files with an unspecified duration keep their track range.
  private static func boundedRange(_ range: CMTimeRange, file: URL) throws -> CMTimeRange {
    guard let duration = try MP4MovieHeader.duration(at: file) else { return range }
    let end = CMTimeMinimum(range.end, duration)
    guard CMTimeCompare(end, range.start) > 0 else { throw AssemblyError.missingTrack }
    return CMTimeRange(start: range.start, end: end)
  }

}

/// Reads the movie timescale and duration without scanning compressed media.
/// Supports ISO BMFF version 0/1 movie headers and 32/64-bit box sizes.
enum MP4MovieHeader {

  static func duration(at url: URL) throws -> CMTime? {
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    let size = try file.seekToEnd()
    guard let movie = try box(named: "moov", within: 0..<size, file: file),
      let header = try box(named: "mvhd", within: movie, file: file)
    else { return nil }
    try file.seek(toOffset: header.lowerBound)
    guard let bytes = try file.read(upToCount: Int(min(header.count, 32))), let version = bytes.first else { return nil }
    let scaleOffset: Int
    let durationLength: Int
    switch version {
    case 0: (scaleOffset, durationLength) = (12, 4)
    case 1: (scaleOffset, durationLength) = (20, 8)
    default: return nil
    }
    guard bytes.count >= scaleOffset + 4 + durationLength else { return nil }
    let scale = integer(bytes[scaleOffset..<(scaleOffset + 4)])
    let duration = integer(bytes[(scaleOffset + 4)..<(scaleOffset + 4 + durationLength)])
    let unspecified = durationLength == 4 ? UInt64(UInt32.max) : UInt64.max
    guard scale > 0, scale <= Int32.max, duration > 0, duration != unspecified, duration <= Int64.max else { return nil }
    return CMTime(value: Int64(duration), timescale: Int32(scale))
  }

  /// Returns a box's payload, stopping safely at incomplete or invalid headers.
  private static func box(named name: String, within bounds: Range<UInt64>, file: FileHandle) throws -> Range<UInt64>? {
    var offset = bounds.lowerBound
    while bounds.upperBound - offset >= 8 {
      try file.seek(toOffset: offset)
      guard let bytes = try file.read(upToCount: 8), bytes.count == 8 else { return nil }
      var length = integer(bytes[0..<4])
      var headerLength: UInt64 = 8
      if length == 1 {
        guard let extended = try file.read(upToCount: 8), extended.count == 8 else { return nil }
        length = integer(extended[...])
        headerLength = 16
      } else if length == 0 {
        length = bounds.upperBound - offset
      }
      guard length >= headerLength, length <= bounds.upperBound - offset else { return nil }
      if String(bytes: bytes[4..<8], encoding: .ascii) == name {
        return (offset + headerLength)..<(offset + length)
      }
      offset += length
    }
    return nil
  }

  private static func integer(_ bytes: Data.SubSequence) -> UInt64 {
    bytes.reduce(0) { ($0 << 8) | UInt64($1) }
  }

}
