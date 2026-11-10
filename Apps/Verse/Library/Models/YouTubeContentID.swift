public nonisolated struct YouTubeContentID: Codable, Identifiable, Hashable, Sendable {

  public var id: String {
    return rawValue
  }

  public var rawValue: String

  public init(rawValue: String) {
    self.rawValue = rawValue
  }

}

// MARK: - Convenience initializer
extension YouTubeContentID {
  public init(_ rawValue: String) {
    self.rawValue = rawValue
  }
}

// MARK: - String literal support for tests/previews
extension YouTubeContentID: ExpressibleByStringLiteral {
  public init(stringLiteral value: String) {
    self.rawValue = value
  }
}

// MARK: - Enable direct string interpolation
extension YouTubeContentID: CustomStringConvertible {
  public var description: String { rawValue }
}
