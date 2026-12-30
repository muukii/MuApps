import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import AmbientLight

struct PosterTests {

  private let tokyo = GeographicCoordinate(latitude: 35.7, longitude: 139.8)
  private let japan = TimeZone(identifier: "Asia/Tokyo")!

  private func moment(
    _ time: String,
    in place: GeographicCoordinate? = nil,
    patternOf day: String? = nil
  ) throws -> PosterMoment {
    PosterMoment(
      date: try Date(time, strategy: .iso8601),
      timeZone: japan,
      coordinate: place ?? tokyo,
      form: .edge,
      pattern: SkyPattern(date: try Date(day ?? time, strategy: .iso8601), timeZone: japan),
      motionTime: 0
    )
  }

  // MARK: - Light

  @Test(arguments: PosterStyle.allCases, PosterFormat.allCases)
  func printsTheLight(style: PosterStyle, format: PosterFormat) async throws {
    let evening = Poster(
      moment: try moment("2026-12-29T16:42:00+09:00"), style: style, format: format,
      hasGrain: false
    )
    let pixels = try pixels(of: await evening.image(scale: 1))
    let colorful = pixels.filter { $0.max() - $0.min() > 80 }
    // The slot of Hour takes a seventh of a story.
    #expect(colorful.count > pixels.count / 15)
  }

  /// Blue and gold are opposites. Without the light an HDR display adds between
  /// them, they meet in gray.
  @Test func keepsTheGlowBetweenBlueAndGold() async throws {
    let afternoon = try moment("2026-12-29T15:50:00+09:00")
    let poster = try await Poster(moment: afternoon, style: .plate, format: .post, hasGrain: false)
      .image(scale: 1)
    // Only the light, inside its margins.
    let print = try pixels(of: poster).enumerated()
      .filter { (60..<660).contains($0.offset % 720) && (200..<756).contains($0.offset / 720) }
      .map(\.element)

    #expect(try brightnessOfColorless(pixels(of: light(afternoon, exposure: 1))) < 200)
    #expect(try brightnessOfColorless(print) > 215)
  }

  /// The mean of the brightest component among the nearly colorless pixels.
  private func brightnessOfColorless(_ pixels: [SIMD3<Int>]) throws -> Double {
    let peaks = pixels
      .filter { $0.max() - $0.min() < 28 }
      .map { Double($0.max()) }
    try #require(!peaks.isEmpty)
    return peaks.reduce(0, +) / Double(peaks.count)
  }

  @Test func keepsThePatternOfTheScreenOnAnotherDay() async throws {
    let today = try moment("2026-12-29T16:42:00+09:00")
    let seenTomorrow = try moment(
      "2026-12-29T16:42:00+09:00", patternOf: "2026-12-30T10:00:00+09:00")
    let images = try await (
      Poster(moment: today, style: .plate, format: .post, hasGrain: false).image(scale: 0.5),
      Poster(moment: seenTomorrow, style: .plate, format: .post, hasGrain: false).image(scale: 0.5)
    )
    let changed = try zip(pixels(of: images.0), pixels(of: images.1))
      .count { $0.distance(to: $1) > 20 }
    #expect(changed > 5_000)
  }

  @Test func keepsDetailInTheBrightestLight() throws {
    let noon = try moment("2026-06-21T12:00:00+09:00")
    let pixels = try pixels(of: light(noon, exposure: 4))
    let blown = pixels.filter { $0.min() == 255 }
    #expect(blown.count < pixels.count / 100)
  }

  @Test func grainRoughensTheLightWithoutChangingItsBrightness() throws {
    let evening = try moment("2026-12-29T16:42:00+09:00")
    let smooth = try pixels(of: light(evening, exposure: 4)).flatMap { [$0.x, $0.y, $0.z] }
    let grained = try pixels(of: light(evening, exposure: 4, grain: 0.1)).flatMap { [$0.x, $0.y, $0.z] }

    let differences = zip(smooth, grained).map { Double($1 - $0) }
    let mean = differences.reduce(0, +) / Double(differences.count)
    let roughness = differences.map(abs).reduce(0, +) / Double(differences.count)
    #expect(abs(mean) < 1)
    #expect(roughness > 3)
  }

  @Test(arguments: PosterStyle.allCases)
  func laysGrainOnTheLightAlone(style: PosterStyle) async throws {
    let evening = try moment("2026-12-29T16:42:00+09:00")
    let smooth = try pixels(
      of: await Poster(moment: evening, style: style, format: .post, hasGrain: false).image(scale: 1))
    let grained = try pixels(
      of: await Poster(moment: evening, style: style, format: .post, hasGrain: true).image(scale: 1))

    let changed = zip(smooth, grained).count { $0 != $1 }
    #expect(changed > smooth.count / 10)
    // Every layout has paper in its upper left corner. A few pixels of the light may
    // have the same color.
    let paper = zip(smooth, grained).filter { $0.0 == smooth[0] }
    #expect(paper.count > smooth.count / 10)
    #expect(paper.count { $0 != $1 } < paper.count / 1_000)
  }

  @Test func drawsAPartAsItIsInTheWhole() throws {
    let evening = try moment("2026-12-29T16:42:00+09:00")
    let whole = try light(evening, exposure: 4, grain: 0.1)
    let part = try light(
      evening, exposure: 4, grain: 0.1, part: CGRect(x: 40, y: 70, width: 25, height: 90))
    let cropped = try #require(
      whole.cropping(to: CGRect(x: 40, y: 70, width: 25, height: 90)))
    #expect(part.width == 25 && part.height == 90)
    #expect(try pixels(of: part) == pixels(of: cropped))
  }

  private func light(_ moment: PosterMoment, exposure: Float, grain: Float = 0, part: CGRect? = nil) throws -> CGImage {
    try #require(
      SkyLightPicture.draw(
        form: moment.form,
        sky: moment.sky(at: moment.date),
        coordinate: moment.coordinate,
        pattern: moment.pattern,
        size: CGSize(width: 200, height: 200),
        scale: 1,
        part: part,
        exposure: exposure,
        grain: grain
      )
    )
  }

  // MARK: - Format

  /// Instagram covers 250 of a story's 1,920 pixels at either end. The light of a summer
  /// noon is nowhere as dark as the type.
  @Test(arguments: PosterStyle.allCases)
  func keepsTypeWhereAStoryShowsIt(style: PosterStyle) async throws {
    let story = try await Poster(
      moment: try moment("2026-06-21T12:00:00+09:00"), style: style, format: .story,
      hasGrain: false
    ).image(scale: 1)
    let rows = try pixels(of: story).enumerated()
      .filter { $0.element.max() < 60 }
      .map { $0.offset / story.width }
    #expect(try #require(rows.min()) >= 167)
    #expect(try #require(rows.max()) < 1_280 - 167)
  }

  // MARK: - File

  @Test(arguments: PosterStyle.allCases, PosterFormat.allCases)
  func sharesAPictureInStandardRange(style: PosterStyle, format: PosterFormat) async throws {
    let poster = Poster(
      moment: try moment("2026-12-29T16:42:00+09:00"), style: style, format: format,
      hasGrain: true
    )
    let source = try #require(
      CGImageSourceCreateWithData(try await poster.jpegData() as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let properties = try #require(
      CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])

    #expect(image.width == 2_160)
    switch format {
    case .story: #expect(image.height == 3_840)
    case .post: #expect(image.height == 2_700)
    }
    #expect(image.bitsPerComponent == 8)
    #expect(properties[kCGImagePropertyProfileName] as? String == "Display P3")
    #expect(properties[kCGImagePropertyGPSDictionary] == nil)
    #expect(CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeHDRGainMap) == nil)
  }

  /// The light of two places some seventeen kilometers apart is alike, so only a printed
  /// coordinate could turn paper into ink. The two differ in whole degrees and in tenths.
  @Test(arguments: PosterStyle.allCases)
  func doesNotTellThePlace(style: PosterStyle) async throws {
    let time = "2026-12-29T16:42:00+09:00"
    let south = GeographicCoordinate(latitude: 35.44, longitude: 139.44)
    let north = GeographicCoordinate(latitude: 35.56, longitude: 139.56)
    let here = Poster(moment: try moment(time, in: south), style: style, format: .post, hasGrain: false)
    let there = Poster(moment: try moment(time, in: north), style: style, format: .post, hasGrain: false)

    let differences = try zip(
      pixels(of: await here.image(scale: 1)), pixels(of: await there.image(scale: 1))
    ).map { $0.distance(to: $1) }
    #expect(differences.max()! < 40)
  }

  // MARK: - Moment

  @Test func tellsTheTimeOfItsTimeZone() throws {
    let evening = try moment("2026-12-29T07:05:00Z")
    #expect(evening.time == "16:05")
    #expect(evening.day == "29 December")
    #expect(evening.year == "2026")
    #expect(evening.edition == "No. 363")
  }

  /// The moon may have set as well as not have risen yet.
  @Test func describesANightWithoutTheMoon() throws {
    #expect(
      try moment("2026-12-14T21:30:00+09:00").summary == "The moon is below the horizon")
    #expect(try moment("2026-12-14T20:30:00+09:00").summary == "The moon is 24% lit")
  }

  /// Berlin's clocks go back on the first day, which has 25 hours, and forward on the second.
  @Test(arguments: [
    "2026-10-25T00:00:00+02:00", "2026-10-25T23:59:59+01:00",
    "2026-03-29T00:00:00+01:00", "2026-03-29T23:59:59+02:00",
  ])
  func hasTwentyFourHoursOnEveryDay(time: String) throws {
    let date = try Date(time, strategy: .iso8601)
    let berlin = TimeZone(identifier: "Europe/Berlin")!
    let moment = PosterMoment(
      date: date,
      timeZone: berlin,
      coordinate: tokyo,
      form: .edge,
      pattern: SkyPattern(date: date, timeZone: berlin),
      motionTime: 0
    )
    let (dates, current) = moment.hours
    #expect(dates.count == 24)
    #expect(dates[current] == moment.date)
    #expect(zip(dates, dates.dropFirst()).allSatisfy { $0 < $1 })
  }

  // MARK: -

  /// Red, green and blue of each pixel, from 0 to 255.
  private func pixels(of image: CGImage) throws -> [SIMD3<Int>] {
    let data = try #require(image.dataProvider?.data as Data?)
    return data.withUnsafeBytes { bytes in
      (0..<image.height).flatMap { y in
        (0..<image.width).map { x in
          let start = y * image.bytesPerRow + x * 4
          return SIMD3(Int(bytes[start]), Int(bytes[start + 1]), Int(bytes[start + 2]))
        }
      }
    }
  }
}

extension SIMD3<Int> {
  fileprivate func distance(to other: Self) -> Int {
    let difference = self &- other
    return Swift.max(difference.max(), -difference.min())
  }
}
