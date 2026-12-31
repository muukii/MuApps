import VerseLibrary
//
//  YouTubeURLParser.swift
//  YouTubeSubtitle
//
//  Created by Claude Code
//

import Foundation
import YouTubeKit

struct YouTubeURLParser {
  static func pasteboardURL(from text: String) -> URL? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: text),
      let scheme = url.scheme?.lowercased(),
      scheme == "https" || scheme == "http",
      let host = url.host?.lowercased(),
      let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    else { return nil }

    let path = url.pathComponents.dropFirst()
    let videoID: String?
    if host == "youtu.be" {
      videoID = path.count == 1 ? path.first : nil
    } else if host == "youtube.com" || host.hasSuffix(".youtube.com")
      || host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com")
    {
      if path == ["watch"] {
        videoID = components.queryItems?.first(where: { $0.name == "v" })?.value
      } else if path.count == 2,
        let kind = path.first,
        ["shorts", "live", "embed", "v"].contains(kind)
      {
        videoID = path.last
      } else {
        videoID = nil
      }
    } else {
      return nil
    }

    guard let videoID,
      videoID.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil
    else { return nil }

    return url
  }

  /// Extracts the video ID from a YouTube URL using YouTubeKit
  static func extractVideoID(from url: URL) -> YouTubeContentID? {
    let youtube = YouTube(url: url)
    return YouTubeContentID(rawValue: youtube.videoID)
  }
}
