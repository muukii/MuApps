import Foundation
import Testing

@testable import JournalShareUI

/// Verifies the Share Extension's review-and-post input is deduplicated before
/// it reaches either surface.
@Suite("Share URL deduplication")
@MainActor
struct JournalShareContentLoaderTests {

  @Test("Keeps the first exact URL and preserves other payloads in order")
  func removesDuplicateLinksBeforeReview() throws {
    let firstURL = try #require(URL(string: "https://example.com/articles/one"))
    let distinctURL = try #require(URL(string: "https://example.com/articles/one?view=reader"))

    let result = JournalShareLoadResult(
      payloads: [
        .init(content: .link(firstURL)),
        .init(content: .text("Read this later")),
        .init(content: .link(firstURL)),
        .init(content: .link(distinctURL)),
        .init(content: .link(firstURL)),
      ],
      warnings: [.init(message: "One unrelated provider could not be loaded.")]
    )
    .removingDuplicateLinks()

    #expect(result.payloads.count == 3)
    #expect(result.warnings.count == 1)

    guard case .link(let retainedFirstURL) = result.payloads[0].content else {
      Issue.record("The first accepted URL must remain the root payload.")
      return
    }
    guard case .text(let retainedText) = result.payloads[1].content else {
      Issue.record("A non-link payload must retain its original position.")
      return
    }
    guard case .link(let retainedDistinctURL) = result.payloads[2].content else {
      Issue.record("A distinct URL must remain in the review payloads.")
      return
    }

    #expect(retainedFirstURL.absoluteString == firstURL.absoluteString)
    #expect(retainedText == "Read this later")
    #expect(retainedDistinctURL.absoluteString == distinctURL.absoluteString)
  }

  @Test("Filters duplicate URL providers before the review sheet receives them")
  func filtersDuplicateURLProvidersAtLoadBoundary() async throws {
    let sharedURL = try #require(URL(string: "https://example.com/shared"))
    let item = NSExtensionItem()
    item.attachments = [
      NSItemProvider(object: sharedURL as NSURL),
      NSItemProvider(object: sharedURL as NSURL),
    ]

    let result = try await JournalShareContentLoader().load(from: [item])

    #expect(result.payloads.count == 1)
    guard case .link(let retainedURL) = result.payloads[0].content else {
      Issue.record("An imported web URL should stay a Link payload.")
      return
    }
    #expect(retainedURL.absoluteString == sharedURL.absoluteString)
  }
}
