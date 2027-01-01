import Testing

@testable import Verse

@Suite("ChatGPT explanation display")
@MainActor
struct ExplanationSectionTests {
  @Test
  func presentsTranslationAndExplanationWithoutRepeatingSubtitle() {
    let output = "## Input\r\n\r\nHello\r\n\r\n## Translation\r\nこんにちは\r\n\r\n## Explanation\r\nA greeting.\r\n\r\n- Informal"
    #expect(ExplanationSection.parse(output, target: "Hello") == [
      .init(title: "Translation", text: "こんにちは"),
      .init(title: "Explanation", text: "A greeting.\n\n- Informal"),
    ])
  }

  @Test
  func keepsUnrecognizedTextAndDifferentInput() {
    let output = "Intro\n## Input\nHello!\n## Notes\nMore"
    #expect(ExplanationSection.parse(output, target: "Hello") == [
      .init(title: nil, text: "Intro"),
      .init(title: "Input", text: "Hello!\n## Notes\nMore"),
    ])
  }

  @Test
  func waitsForPartialHeadingsAndEchoesOnlyWhileStreaming() {
    let partial = "## Input\nHel"
    #expect(ExplanationSection.parse(partial, target: "Hello", streaming: true).isEmpty)
    #expect(ExplanationSection.parse(partial, target: "Hello") == [.init(title: "Input", text: "Hel")])
    let output = "## Translation\nこんにちは\n## Expl"
    #expect(ExplanationSection.parse(output, target: "Hello", streaming: true) == [
      .init(title: "Translation", text: "こんにちは")
    ])
  }
}
