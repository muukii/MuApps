import Foundation
import Testing

@testable import Tinycurve

/// Locks the finite physical response used only while a Reply thread appears.
@Suite("Creation Reply thread entrance motion")
struct CreationReplyThreadEntranceMotionTests {

  @Test("Starts at the Replying knot and reaches the selected Card")
  func progressesFromZeroToOne() {
    #expect(CreationReplyThreadEntranceMotion.progress(after: -0.1) == 0)
    #expect(CreationReplyThreadEntranceMotion.progress(after: 0) == 0)
    #expect(
      CreationReplyThreadEntranceMotion.progress(
        after: CreationReplyThreadEntranceMotion.duration
      ) == 1
    )
    #expect(
      CreationReplyThreadEntranceMotion.progress(
        after: CreationReplyThreadEntranceMotion.duration * 2
      ) == 1
    )
  }

  @Test("Uses a monotonic critically damped draw response")
  func progressesWithoutRetractingTheThread() {
    let samples = (0...8).map { sample in
      CreationReplyThreadEntranceMotion.progress(
        after: CreationReplyThreadEntranceMotion.duration * Double(sample) / 8
      )
    }

    for (current, next) in zip(samples, samples.dropFirst()) {
      #expect(current <= next)
    }
  }

  @Test("Provides only a finite schedule for the entrance")
  func finishesTheTimelineSchedule() {
    let start = Date(timeIntervalSinceReferenceDate: 1_000)
    let dates = CreationReplyThreadEntranceMotion.dates(startingAt: start)

    #expect(dates.first == start)
    #expect(dates.last == start.addingTimeInterval(CreationReplyThreadEntranceMotion.duration))
    #expect(dates.count < 60)
  }
}
