import Testing

@testable import Farg
@testable import FargMedia

@Suite("Editor Input panel")
@MainActor
struct EditorInputPanelTests {

  @Test
  func eachVisibleChoiceAuthorsItsMatchingMode() {
    #expect(
      EditorInputStrategy.daVinciIntermediate.inputConversionMode
        == .daVinciWideGamutIntermediate
    )
    #expect(EditorInputStrategy.baseLUT.inputConversionMode == .baseLUT)
  }

  @Test
  func storedModesRestoreTheirMatchingVisibleChoice() {
    #expect(
      EditorInputStrategy(
        inputConversionMode: .daVinciWideGamutIntermediate
      ) == .daVinciIntermediate
    )
    #expect(
      EditorInputStrategy(inputConversionMode: .baseLUT) == .baseLUT
    )
  }

  @Test
  func appIntentNoConversionFallsBackToTheCSTChoice() {
    #expect(
      EditorInputStrategy(inputConversionMode: .noConversion)
        == .daVinciIntermediate
    )
  }
}
