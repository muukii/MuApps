//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AVFoundation
import CoreImage
import Testing

@testable import FargMotionBlur

struct MotionBlurPreProcessorTests {

  @Test
  func zeroBasedCompositionTimeMapsBackToNonzeroSourceTimeline() {
    let sourceStart = CMTime(value: 300, timescale: 60)
    let frameDuration = CMTime(value: 2, timescale: 60)
    let compositionTime = CMTime(value: 60, timescale: 60)
    let instruction = makeInstruction(
      mode: .opticalFlow(
        strength: MotionBlurStrengthSource(strength: 50)
      ),
      sourceTimeRange: CMTimeRange(
        start: sourceStart,
        duration: CMTime(value: 120, timescale: 60)
      ),
      frameDuration: frameDuration
    )

    let times = instruction.sourcePresentationTimes(at: compositionTime)

    #expect(times.previous == sourceStart + compositionTime - frameDuration)
    #expect(times.current == sourceStart + compositionTime)
    #expect(times.next == sourceStart + compositionTime + frameDuration)
  }

  @Test
  func temporalTimesClampToTheHalfOpenSourceRange() {
    let sourceStart = CMTime(value: 300, timescale: 60)
    let duration = CMTime(value: 120, timescale: 60)
    let frameDuration = CMTime(value: 2, timescale: 60)
    let timeRange = CMTimeRange(start: sourceStart, duration: duration)
    let instruction = makeInstruction(
      mode: .opticalFlow(
        strength: MotionBlurStrengthSource(strength: 50)
      ),
      sourceTimeRange: timeRange,
      frameDuration: frameDuration
    )

    let firstTimes = instruction.sourcePresentationTimes(at: .zero)
    let finalTimes = instruction.sourcePresentationTimes(at: duration)
    let finalSourceTick = timeRange.end - CMTime(value: 1, timescale: 60)

    #expect(firstTimes.previous == sourceStart)
    #expect(firstTimes.current == sourceStart)
    #expect(finalTimes.current == finalSourceTick)
    #expect(finalTimes.next == finalSourceTick)
    #expect(timeRange.containsTime(finalSourceTick))
  }

  @Test
  func currentFrameRunsPreProcessorBeforePostProcessorAtSourceTime() throws {
    let recorder = ProcessingRecorder()
    let sourceStart = CMTime(value: 300, timescale: 60)
    let compositionTime = CMTime(value: 30, timescale: 60)
    let sourceTime = sourceStart + compositionTime
    let instruction = makeInstruction(
      sourceTimeRange: CMTimeRange(
        start: sourceStart,
        duration: CMTime(value: 120, timescale: 60)
      ),
      preProcessor: { image, _, presentationTime in
        recorder.record(.pre(presentationTime))
        return image
      },
      postProcessor: { image, _, presentationTime in
        recorder.record(.post(presentationTime))
        return image
      }
    )
    let image = finiteImage(size: CGSize(width: 64, height: 48))

    _ = try instruction.outputImage(
      from: image,
      preprocessingSourceTime: sourceTime,
      compositionTime: compositionTime
    )

    #expect(recorder.events == [.pre(sourceTime), .post(compositionTime)])
  }

  @Test
  func nilPreProcessorPreservesTheExistingImagePath() throws {
    let image = finiteImage(size: CGSize(width: 64, height: 48))
    let instruction = makeInstruction()

    let processorImage = try instruction.preprocessedProcessorImage(
      image,
      at: .zero
    )
    let outputImage = try instruction.outputImage(
      from: image,
      preprocessingSourceTime: .zero,
      compositionTime: .zero
    )

    #expect(processorImage === image)
    #expect(outputImage === image)
  }

  @Test
  func opticalFlowPreProcessesAllThreeInputsInDisplaySpace() throws {
    let recorder = ProcessingRecorder()
    let sourceStart = CMTime(value: 300, timescale: 60)
    let frameDuration = CMTime(value: 2, timescale: 60)
    let compositionTime = CMTime(value: 60, timescale: 60)
    let processorSize = CGSize(width: 32, height: 24)
    let renderSize = CGSize(width: 64, height: 48)
    let geometry = MotionBlurFrameGeometry(
      sourceEncodedSize: processorSize,
      sourceDisplaySize: renderSize,
      processorInputSize: processorSize,
      compositionRenderSize: renderSize,
      sourceToProcessorTransform: .identity,
      processorToRenderTransform: CGAffineTransform(scaleX: 2, y: 2),
      usesSourceBuffersDirectly: false
    )
    let instruction = makeInstruction(
      mode: .opticalFlow(
        strength: MotionBlurStrengthSource(strength: 50)
      ),
      sourceTimeRange: CMTimeRange(
        start: sourceStart,
        duration: CMTime(value: 180, timescale: 60)
      ),
      frameDuration: frameDuration,
      geometry: geometry,
      preProcessor: { image, renderExtent, presentationTime in
        recorder.record(.pre(presentationTime))
        #expect(image.extent == renderExtent)
        return image
      }
    )
    let sourceTimes = instruction.sourcePresentationTimes(
      at: compositionTime
    )
    let processorImage = finiteImage(size: processorSize)

    for sourceTime in [
      sourceTimes.previous,
      sourceTimes.current,
      sourceTimes.next,
    ].compactMap({ $0 }) {
      let result = try instruction.preprocessedProcessorImage(
        processorImage,
        at: sourceTime
      )
      #expect(result.extent == CGRect(origin: .zero, size: processorSize))
    }

    #expect(
      recorder.events
        == [
          .pre(sourceStart + compositionTime - frameDuration),
          .pre(sourceStart + compositionTime),
          .pre(sourceStart + compositionTime + frameDuration),
        ]
    )
  }
}

private func makeInstruction(
  mode: MotionBlurRenderingMode = .currentFrame,
  sourceTimeRange: CMTimeRange = CMTimeRange(
    start: .zero,
    duration: CMTime(value: 1, timescale: 1)
  ),
  frameDuration: CMTime = CMTime(value: 1, timescale: 30),
  geometry: MotionBlurFrameGeometry = MotionBlurFrameGeometry(
    sourceEncodedSize: CGSize(width: 64, height: 48),
    sourceDisplaySize: CGSize(width: 64, height: 48),
    processorInputSize: CGSize(width: 64, height: 48),
    compositionRenderSize: CGSize(width: 64, height: 48),
    sourceToProcessorTransform: .identity,
    processorToRenderTransform: .identity,
    usesSourceBuffersDirectly: true
  ),
  preProcessor: MotionBlurVideoCompositionBuilder.PreProcessor? = nil,
  postProcessor: @escaping MotionBlurVideoCompositionBuilder.PostProcessor = {
    image,
    _,
    _ in image
  }
) -> MotionBlurCompositionInstruction {
  MotionBlurCompositionInstruction(
    timeRange: CMTimeRange(
      start: .zero,
      duration: sourceTimeRange.duration
    ),
    previousTrackID: 101,
    currentTrackID: 102,
    nextTrackID: 103,
    renderingMode: mode,
    quality: .normal,
    allowsRealtimeFrameDropping: false,
    frameDuration: frameDuration,
    sourceTimeRange: sourceTimeRange,
    geometry: geometry,
    ciContext: CIContext(),
    preProcessor: preProcessor,
    postProcessor: postProcessor
  )
}

private func finiteImage(size: CGSize) -> CIImage {
  CIImage(color: .red).cropped(
    to: CGRect(origin: .zero, size: size)
  )
}

private final class ProcessingRecorder: @unchecked Sendable {

  enum Event: Equatable {
    case pre(CMTime)
    case post(CMTime)
  }

  private let lock = NSLock()
  private var storedEvents: [Event] = []

  var events: [Event] {
    lock.lock()
    defer {
      lock.unlock()
    }
    return storedEvents
  }

  func record(_ event: Event) {
    lock.lock()
    storedEvents.append(event)
    lock.unlock()
  }
}
