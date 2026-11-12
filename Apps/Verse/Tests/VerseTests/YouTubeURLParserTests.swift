import Foundation
import Testing

@testable import Verse

@Suite("YouTube pasteboard URLs")
@MainActor
struct YouTubeURLParserTests {

  @Test(arguments: [
    "https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PL123&t=42",
    "https://youtu.be/dQw4w9WgXcQ?si=share",
    "https://m.youtube.com/shorts/dQw4w9WgXcQ",
    "https://youtube.com/live/dQw4w9WgXcQ",
    "https://www.youtube.com/embed/dQw4w9WgXcQ",
    "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ",
    "https://music.youtube.com/watch?v=dQw4w9WgXcQ",
    "http://youtube.com/watch?v=dQw4w9WgXcQ",
    "HTTPS://WWW.YOUTUBE.COM/watch?v=dQw4w9WgXcQ",
  ])
  func acceptsVideoURLs(_ text: String) {
    #expect(YouTubeURLParser.pasteboardURL(from: text)?.absoluteString == text)
  }

  @Test
  func trimsSurroundingWhitespace() {
    let url = "https://youtu.be/dQw4w9WgXcQ"

    #expect(YouTubeURLParser.pasteboardURL(from: " \n\t\(url)\n ")?.absoluteString == url)
  }

  @Test(arguments: [
    "",
    "copied text",
    "dQw4w9WgXcQ",
    "https://example.com/watch?v=dQw4w9WgXcQ",
    "https://youtube.com.example.com/watch?v=dQw4w9WgXcQ",
    "https://notyoutube.com/watch?v=dQw4w9WgXcQ",
    "https://youtube.com@evil.example/watch?v=dQw4w9WgXcQ",
    "ftp://youtube.com/watch?v=dQw4w9WgXcQ",
    "youtube.com/watch?v=dQw4w9WgXcQ",
    "https://youtube.com/",
    "https://youtube.com/watch",
    "https://youtube.com/playlist?list=PL12345678901",
    "https://youtube.com/channel/UC12345678901",
    "https://youtu.be/short",
    "https://youtube.com/watch?v=dQw4w9WgXcQextra",
    "https://youtube.com/shorts/dQw4w9WgXcQ/extra",
    "https://youtube.com/watch?v=dQw4w9WgXc!",
  ])
  func ignoresUnrelatedOrMalformedContent(_ text: String) {
    #expect(YouTubeURLParser.pasteboardURL(from: text) == nil)
  }

}
