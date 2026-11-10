import VerseLibrary

extension TranscriptionEntry: TranscriptionDisplayable {
  var displayText: String { text }
  var displayWordTimings: [Subtitle.WordTiming]? { wordTimings.isEmpty ? nil : wordTimings }
  var displayFormattedTime: String { formattedTime }
}
