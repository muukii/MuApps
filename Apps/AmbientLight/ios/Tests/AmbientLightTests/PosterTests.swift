import CoreGraphics
import Foundation
import ImageIO
import Testing
import UIKit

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

  private func poster(
    _ moment: PosterMoment,
    _ style: PosterStyle = .plate,
    _ format: PosterFormat = .post,
    typeface: PosterTypeface = .compressed,
    hasGrain: Bool = false
  ) -> Poster {
    Poster(moment: moment, style: style, format: format, typeface: typeface, hasGrain: hasGrain)
  }

  // MARK: - Light

  @Test(arguments: PosterStyle.allCases, PosterTypeface.allCases)
  func printsTheLight(style: PosterStyle, typeface: PosterTypeface) async throws {
    let evening = try moment("2026-12-29T16:42:00+09:00")
    for format in PosterFormat.allCases {
      let pixels = try pixels(
        of: await poster(evening, style, format, typeface: typeface).image(scale: 0.25))
      let colorful = pixels.filter { $0.max() - $0.min() > 80 }
      // The slot of Hour takes a seventh of a story, and thin digits even less.
      #expect(colorful.count > pixels.count / 20)
    }
  }

  /// Blue and gold are opposites. Without the light an HDR display adds between
  /// them, they meet in gray.
  @Test func keepsTheGlowBetweenBlueAndGold() async throws {
    let afternoon = try moment("2026-12-29T15:50:00+09:00")
    let plate = try await poster(afternoon).image(scale: 1)
    // Only the light, inside its margins.
    let print = try pixels(of: plate).enumerated()
      .filter { (60..<660).contains($0.offset % 720) && (330..<770).contains($0.offset / 720) }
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
      poster(today).image(scale: 0.5),
      poster(seenTomorrow).image(scale: 0.5)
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
      of: await poster(evening, style).image(scale: 1))
    let grained = try pixels(
      of: await poster(evening, style, hasGrain: true).image(scale: 1))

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

  // MARK: - Type

  /// Instagram covers 250 of a story's 1,920 pixels at either end. The light of a summer
  /// noon is nowhere as dark as the type, and its dark hours lie inside the same margins.
  @Test(arguments: PosterStyle.allCases, PosterTypeface.allCases)
  func keepsTypeInsideTheMargins(style: PosterStyle, typeface: PosterTypeface) async throws {
    for time in ["2026-06-21T12:00:00+09:00", "2026-06-21T11:11:00+09:00"] {
      for format in PosterFormat.allCases {
        let image = try await poster(try moment(time), style, format, typeface: typeface)
          .image(scale: 0.5)
        let ink = try #require(try inkBounds(of: image))
          .applying(CGAffineTransform(scaleX: 2, y: 2))
        // Round digits reach a little beyond the flat ones.
        let area = format.area(margin: 40).insetBy(dx: -4, dy: -9)
        #expect(area.contains(ink), "\(time) \(format): \(ink)")
      }
    }
  }

  /// The smallest rectangle around all pixels as dark as type.
  private func inkBounds(of image: CGImage) throws -> CGRect? {
    let data = try #require(image.dataProvider?.data as Data?)
    return data.withUnsafeBytes { bytes in
      var bounds: CGRect?
      for y in 0..<image.height {
        let row = y * image.bytesPerRow
        func isInk(_ x: Int) -> Bool {
          let pixel = row + x * 4
          return bytes[pixel] < 60 && bytes[pixel + 1] < 60 && bytes[pixel + 2] < 60
        }
        guard
          let first = (0..<image.width).first(where: isInk),
          let last = (0..<image.width).last(where: isInk)
        else { continue }
        let line = CGRect(x: first, y: y, width: last - first + 1, height: 1)
        bounds = bounds?.union(line) ?? line
      }
      return bounds
    }
  }

  @Test(arguments: PosterTypeface.allCases)
  func fillsTheMeasureWithoutSpreadingOnes(typeface: PosterTypeface) throws {
    let canvas = try canvas(typeface: typeface)
    let box = CGSize(width: 640, height: 311)
    let zeros = canvas.headline(["00:00"], in: box, tallest: 250)
    let ones = canvas.headline(["11:11"], in: box, tallest: 250)
    #expect(abs(zeros.size.width - box.width) < 1)
    #expect(ones.size.width < box.width + 1)
    #expect(ones.face.capHeight < zeros.face.capHeight * 1.3)
    // As close together as the typeface sets them.
    let natural = typeface.display.tracking / typeface.display.size
    #expect(abs(ones.face.tracking / ones.face.size - natural) < 0.001)
  }

  /// A third line would run into the light.
  @Test(
    arguments: [
      "The sun is 28° below the horizon", "The sun is 48° above the horizon",
      "The moon is below the horizon", "The moon is 100% lit",
    ],
    PosterTypeface.allCases
  )
  func tellsTheSkyInTwoLines(summary: String, typeface: PosterTypeface) throws {
    let canvas = try canvas(typeface: typeface)
    let lines = canvas.lines(summary, within: 168)
    #expect(lines.count <= 2)
    #expect(lines.joined(separator: " ") == summary)
    #expect(lines.allSatisfy { typeface.small.path($0).boundingBoxOfPath.width <= 168 })
  }

  private func canvas(typeface: PosterTypeface) throws -> PosterCanvas {
    try #require(
      PosterCanvas(
        moment: try moment("2026-12-29T16:42:00+09:00"), format: .post, typeface: typeface,
        hasGrain: false, scale: 0.1
      )
    )
  }

  // MARK: - File

  @Test(arguments: PosterStyle.allCases, PosterFormat.allCases)
  func sharesAPictureInStandardRange(style: PosterStyle, format: PosterFormat) async throws {
    let poster = poster(
      try moment("2026-12-29T16:42:00+09:00"), style, format, hasGrain: true)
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

  @MainActor
  @Test func leavesTheStoryWhereInstagramLooksForIt() async throws {
    let jpeg = try await poster(
      try moment("2026-12-29T16:42:00+09:00"), .disc, .story, hasGrain: true
    ).jpegData()
    InstagramStory.place(background: jpeg)
    defer { UIPasteboard.general.items = [] }

    #expect(UIPasteboard.general.numberOfItems == 1)
    #expect(
      UIPasteboard.general.data(
        forPasteboardType: "com.instagram.sharedSticker.backgroundImage") == jpeg)
  }

  /// The light of two places some seventeen kilometers apart is alike, so only a printed
  /// coordinate could turn paper into ink. The two differ in whole degrees and in tenths.
  @Test(arguments: PosterStyle.allCases)
  func doesNotTellThePlace(style: PosterStyle) async throws {
    let time = "2026-12-29T16:42:00+09:00"
    let south = GeographicCoordinate(latitude: 35.44, longitude: 139.44)
    let north = GeographicCoordinate(latitude: 35.56, longitude: 139.56)
    let here = poster(try moment(time, in: south), style)
    let there = poster(try moment(time, in: north), style)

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
