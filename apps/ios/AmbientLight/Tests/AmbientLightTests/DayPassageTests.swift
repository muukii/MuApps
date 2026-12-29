import Foundation
import Testing

@testable import AmbientLight

struct DayPassageTests {

  private let start = Date(timeIntervalSince1970: 1_798_300_000)
  /// 16:20 in Tokyo on 27 December 2026.
  private let arrival = Date(timeIntervalSince1970: 1_798_356_000)
  private let tokyo = GeographicCoordinate(latitude: 35.7, longitude: 139.8)

  @Test("Plays the last 24 hours in order, then follows the real time")
  func playsTheLastDay() {
    let passage = DayPassage(coordinate: tokyo, start: start, arrival: arrival)
    let dates = stride(from: 0, through: DayPassage.duration, by: 0.1).map {
      passage.skyDate(at: start.addingTimeInterval($0))
    }

    #expect(abs(dates[0].timeIntervalSince(arrival) + 24 * 3_600) < 1)
    #expect(zip(dates, dates.dropFirst()).allSatisfy { $0 < $1 })

    let end = start.addingTimeInterval(DayPassage.duration)
    #expect(abs(passage.skyDate(at: end).timeIntervalSince(arrival)) < 1)
    #expect(abs(passage.skyDate(at: end + 60).timeIntervalSince(arrival + 60)) < 1)
  }

  @Test("Hands the light over once the day has passed")
  func endsPlaying() {
    let passage = DayPassage(coordinate: tokyo, start: start, arrival: arrival)
    let end = start.addingTimeInterval(DayPassage.duration)

    #expect(passage.playingDate(at: end - 1) == passage.skyDate(at: end - 1))
    #expect(passage.playingDate(at: end) == nil)
  }

  @Test("Passes sunrise more slowly than midday")
  func slowsDownAtSunrise() {
    let passage = DayPassage(coordinate: tokyo, start: start, arrival: arrival)
    func playingTime(hoursBeforeArrival hours: ClosedRange<Double>) -> Int {
      stride(from: 0, to: DayPassage.duration, by: 0.01).count {
        let sky = passage.skyDate(at: start.addingTimeInterval($0))
        return hours.contains(arrival.timeIntervalSince(sky) / 3_600)
      }
    }

    // Sunrise is near 6:50 and the sun is highest near 11:40.
    #expect(playingTime(hoursBeforeArrival: 9...10) > 2 * playingTime(hoursBeforeArrival: 4...5))
  }

  @Test("Writes times that never run backward and end at the exact present")
  func writesReadableTimes() {
    let passage = DayPassage(coordinate: tokyo, start: start, arrival: arrival)
    let dates = stride(from: 0, through: DayPassage.duration, by: 1.0 / 15).map {
      passage.readableDate(at: start.addingTimeInterval($0))
    }

    #expect(zip(dates, dates.dropFirst()).allSatisfy { $0 <= $1 })
    #expect(dates[30].timeIntervalSinceReferenceDate.remainder(dividingBy: 600) == 0)

    let end = start.addingTimeInterval(DayPassage.duration)
    #expect(passage.readableDate(at: end) == passage.skyDate(at: end))
  }
}
