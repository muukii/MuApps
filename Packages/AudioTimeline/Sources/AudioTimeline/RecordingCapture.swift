import AVFAudio
import Foundation
import os

/// The input callback and transport commands share only this lock-protected writer.
final class RecordingCapture: Sendable {

  private struct Region {

    let windowID: UUID
    let sourceStart: AVAudioFramePosition
    var frameCount: AVAudioFramePosition
    let position: TimeInterval
    let rate: Double

  }

  private struct Window {

    let id = UUID()
    let clock: TimelineClock
    let start: UInt64
    var end: UInt64?

  }

  private struct State {

    var file: AVAudioFile?
    var windows: [Window] = []
    var regions: [Region] = []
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

  func setClock(
    _ clock: TimelineClock?,
    notBefore: UInt64? = nil,
    at time: UInt64 = mach_absolute_time()
  ) {
    state.withLockUnchecked { state in
      if let last = state.windows.indices.last, state.windows[last].end == nil {
        state.windows[last].end = time
      }
      if let clock {
        state.windows.append(Window(clock: clock, start: max(clock.hostTime, notBefore ?? clock.hostTime)))
      }
    }
  }

  func consume(_ buffer: AVAudioPCMBuffer, at time: AVAudioTime) {
    state.withLockUnchecked { state in
      guard !state.windows.isEmpty, let file = state.file, state.error == nil else {
        return
      }
      guard time.isHostTimeValid else {
        state.error = AudioTimeline.Failure.missingInputTimestamp
        return
      }
      for window in state.windows {
        let clock = window.clock
        let elapsed = clock.elapsed(at: time.hostTime) + alignmentOffset
        guard (clock.start + elapsed * clock.rate).isFinite else {
          state.error = AudioTimeline.Failure.invalidPosition
          return
        }
        let gate: TimeInterval
        if window.start > time.hostTime {
          gate = AVAudioTime.seconds(forHostTime: window.start - time.hostTime)
        } else {
          gate = 0
        }
        // Gate microphone time at the transport window, but trim aligned positions only at timeline zero.
        let untilZero = -clock.start / clock.rate - elapsed
        let first = Int(min(Double(buffer.frameLength), max(0, ceil(max(untilZero, gate) * sampleRate))))
        var last = Int(buffer.frameLength)
        if let end = window.end {
          if end <= time.hostTime {
            continue
          }
          let untilPause = AVAudioTime.seconds(forHostTime: end - time.hostTime) * sampleRate
          last = Int(min(Double(last), ceil(untilPause)))
        }
        if clock.loop == nil {
          let untilEnd = ((clock.end - clock.start) / clock.rate - elapsed) * sampleRate
          last = Int(min(Double(last), max(0, ceil(untilEnd))))
        }
        guard last > first else {
          continue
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
          return
        }

        var frame = first
        while frame < last {
          let unwrapped = clock.start + (elapsed + Double(frame) / sampleRate) * clock.rate
          let position: TimeInterval
          let end: TimeInterval
          if let loop = clock.loop {
            if unwrapped < loop.lowerBound {
              position = unwrapped
              end = loop.lowerBound
            } else {
              let length = loop.upperBound - loop.lowerBound
              position = loop.lowerBound + (unwrapped - loop.lowerBound).truncatingRemainder(dividingBy: length)
              end = loop.upperBound
            }
          } else {
            position = unwrapped
            end = clock.end
          }
          let available = max(1, ceil((end - position) / clock.rate * sampleRate - 0.000001))
          let count = Int(min(Double(last - frame), available))
          let sourceStart = state.sourcePosition + AVAudioFramePosition(frame - first)
          if let previous = state.regions.last, previous.windowID == window.id,
            previous.sourceStart + previous.frameCount == sourceStart,
            previous.rate == clock.rate,
            abs(previous.position + Double(previous.frameCount) / sampleRate * clock.rate - position)
              < 0.5 / sampleRate * clock.rate
          {
            state.regions[state.regions.count - 1].frameCount += AVAudioFramePosition(count)
          } else {
            state.regions.append(Region(
              windowID: window.id,
              sourceStart: sourceStart,
              frameCount: AVAudioFramePosition(count),
              position: max(0, position),
              rate: clock.rate
            ))
          }
          frame += count
        }
        state.sourcePosition += AVAudioFramePosition(last - first)
      }
      // A tap can deliver samples from before a transport command. Keep their old mapping
      // until that buffer has arrived, then discard closed windows to bound the history.
      state.windows.removeAll { window in
        guard let end = window.end else {
          return false
        }
        if end <= time.hostTime {
          return true
        }
        return AVAudioTime.seconds(forHostTime: end - time.hostTime) <= Double(buffer.frameLength) / sampleRate
      }
    }
  }

  func finish() throws -> [AudioTimeline.Clip] {
    try state.withLockUnchecked { state in
      state.windows = []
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
