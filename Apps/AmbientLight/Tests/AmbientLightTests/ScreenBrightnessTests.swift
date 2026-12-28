import Testing

@testable import AmbientLight

struct ScreenBrightnessTests {

  /// Readings taken on an iPhone right after the slider set each level.
  @Test(arguments: [(0.5647, 0.55), (0.8086, 0.80), (0.7267, 0.75), (0.5838, 0.60)])
  func roundedReadingKeepsTheChosenLevel(chosen: Double, reading: Double) {
    #expect(ScreenBrightness.level(reading: reading, applied: chosen) == chosen)
  }

  @Test func changeFromElsewhereIsFollowed() {
    #expect(ScreenBrightness.level(reading: 0.30, applied: 0.5647) == 0.30)
    #expect(ScreenBrightness.level(reading: 0.60, applied: 0.5647) == 0.60)
  }

  @Test func readingIsShownBeforeCalmLightAppliesALevel() {
    #expect(ScreenBrightness.level(reading: 0.45, applied: nil) == 0.45)
  }
}
