import AVFAudio
import Foundation
import os

/// The input callback and transport commands share only this lock-protected writer.
final class RecordingCapture: Sendable {

  private struct Region {

    let sourceStart: AVAudioFramePosition
    var frameCount: AVAudioFramePosition
    let position: TimeInterval
    let rate: Double

  }

  private struct State {

    var file: AVAudioFile?
    var clock: TimelineClock?
    var notBefore: UInt64 = 0
    var regions: [Region] = []
    var canExtendRegion = false
    var sourcePosition: AVAudioFramePosition = 0
    var error: (any Error)?

  }

  private let state: OSAllocatedUnfairLock<State>
  private let url: URL
  private let sampleRate: Double
  private let alignmentOffset: TimeInterval

  var error: (any Error)? {
    state.withLockUnchecked { $0.error }
  }

  init(url: URL, format: AVAudioFormat, alignmentOffset: TimeInterval = 0) throws {
    self.url = url
    self.sampleRate = format.sampleRate
    self.alignmentOffset = alignmentOffset
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    self.state = OSAllocatedUnfairLock(uncheckedState: State(file: file))
  }

  func setClock(_ clock: TimelineClock?, notBefore: UInt64? = nil) {
    state.withLockUnchecked { state in
      state.clock = clock
      state.notBefore = notBefore ?? clock?.hostTime ?? 0
      state.canExtendRegion = false
    }
  }

  func consume(_ buffer: AVAudioPCMBuffer, at time: AVAudioTime) {
    state.withLockUnchecked { state in
      guard let clock = state.clock, let file = state.file, state.error == nil else {
        return
      }
      guard time.isHostTimeValid else {
        state.error = AudioTimeline.Failure.missingInputTimestamp
        return
      }
      let elapsed = clock.elapsed(at: time.hostTime) + alignmentOffset
      guard (clock.start + elapsed * clock.rate).isFinite else {
        state.error = AudioTimeline.Failure.invalidPosition
        return
      }
      let gate: TimeInterval
      if state.notBefore > time.hostTime {
        gate = AVAudioTime.seconds(forHostTime: state.notBefore - time.hostTime)
      } else {
        gate = 0
      }
      let first = Int(min(Double(buffer.frameLength), max(0, ceil(max(-elapsed, gate) * sampleRate))))
      var last = Int(buffer.frameLength)
      if clock.loop == nil {
        let untilEnd = ((clock.end - clock.start) / clock.rate - elapsed) * sampleRate
        last = Int(min(Double(last), max(0, ceil(untilEnd))))
      }
      guard last > first else {
        return
      }
      do {
        let written: AVAudioPCMBuffer
        if first == 0, last == Int(buffer.frameLength) {
          written = buffer
        } else {
          written = try copy(buffer, frames: first..<last)
        }
        try file.write(from: written)
      } catch {
        state.error = error
        state.clock = nil
        return
      }

      var frame = first
      while frame < last {
        let unwrapped = clock.start + (elapsed + Double(frame) / sampleRate) * clock.rate
        let position: TimeInterval
        let end: TimeInterval
        if let loop = clock.loop {
          let length = loop.upperBound - loop.lowerBound
          position = loop.lowerBound + (unwrapped - loop.lowerBound).truncatingRemainder(dividingBy: length)
          end = loop.upperBound
        } else {
          position = unwrapped
          end = clock.end
        }
        let available = max(1, ceil((end - position) / clock.rate * sampleRate - 0.000001))
        let count = Int(min(Double(last - frame), available))
        let sourceStart = state.sourcePosition + AVAudioFramePosition(frame - first)
        if state.canExtendRegion, let previous = state.regions.last,
          previous.sourceStart + previous.frameCount == sourceStart,
          previous.rate == clock.rate,
          abs(previous.position + Double(previous.frameCount) / sampleRate * clock.rate - position)
            < 0.5 / sampleRate * clock.rate
        {
          state.regions[state.regions.count - 1].frameCount += AVAudioFramePosition(count)
        } else {
          state.regions.append(Region(
            sourceStart: sourceStart,
            frameCount: AVAudioFramePosition(count),
            position: max(0, position),
            rate: clock.rate
          ))
        }
        state.canExtendRegion = true
        frame += count
      }
      state.sourcePosition += AVAudioFramePosition(last - first)
    }
  }

  func finish() throws -> [AudioTimeline.Clip] {
    try state.withLockUnchecked { state in
      state.clock = nil
      // Releasing the only writer finalizes the header on iOS 17 / macOS 14 as well.
      state.file = nil
      if let error = state.error {
        throw error
      }
      return state.regions.map { region in
        AudioTimeline.Clip(
          url: url,
          sourceStart: Double(region.sourceStart) / sampleRate,
          sourceDuration: Double(region.frameCount) / sampleRate,
          position: region.position,
          timelineRate: region.rate
        )
      }
    }
  }

  private func copy(_ buffer: AVAudioPCMBuffer, frames: Range<Int>) throws -> AVAudioPCMBuffer {
    guard let result = AVAudioPCMBuffer(
      pcmFormat: buffer.format,
      frameCapacity: AVAudioFrameCount(frames.count)
    ) else {
      throw AudioTimeline.Failure.unavailableInput
    }
    result.frameLength = AVAudioFrameCount(frames.count)
    let bytesPerFrame = Int(buffer.format.streamDescription.pointee.mBytesPerFrame)
    let source = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
    let destination = UnsafeMutableAudioBufferListPointer(result.mutableAudioBufferList)
    for index in source.indices {
      memcpy(
        destination[index].mData!,
        source[index].mData!.advanced(by: frames.lowerBound * bytesPerFrame),
        frames.count * bytesPerFrame
      )
    }
    return result
  }

}
