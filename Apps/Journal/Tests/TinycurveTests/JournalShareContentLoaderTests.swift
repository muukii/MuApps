import Foundation
import JournalVault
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

  @Test(
    "Equivalent HTTP URLs retain the first original payload and post URL",
    arguments: [
      ["https://graphpaper-tokyo.com", "https://graphpaper-tokyo.com/"],
      ["https://graphpaper-tokyo.com/", "https://graphpaper-tokyo.com"],
      ["HTTPS://GraphPaper-Tokyo.com/catalog", "https://graphpaper-tokyo.com/catalog"],
      ["https://graphpaper-tokyo.com:443/catalog", "https://graphpaper-tokyo.com/catalog"],
      ["http://graphpaper-tokyo.com:80/catalog", "http://graphpaper-tokyo.com/catalog"],
      ["HTTPS://GraphPaper-Tokyo.com:443", "https://graphpaper-tokyo.com/"],
      ["http://[FE80::A%25en0]:80", "http://[fe80::a%25en0]/"],
    ]
  )
  func removesEquivalentLinks(urlStrings: [String]) throws {
    let firstURL = try #require(URL(string: urlStrings[0]))
    let secondURL = try #require(URL(string: urlStrings[1]))
    let firstPayload = JournalSharePayload(content: .link(firstURL))
    let comment = JournalSharePayload(content: .text("Read this later"))
    let warning = JournalShareLoadWarning(message: "One unrelated provider could not be loaded.")

    let result = JournalShareLoadResult(
      payloads: [firstPayload, comment, .init(content: .link(secondURL))],
      warnings: [warning]
    ).removingDuplicateLinks()

    #expect(result.payloads.map(\.id) == [firstPayload.id, comment.id])
    #expect(result.warnings.map(\.id) == [warning.id])
    #expect(result.payloads.first?.cardDraft().text == firstURL.absoluteString)
  }

  @Test(
    "Distinct destinations remain separate even when their host titles match",
    arguments: [
      ["http://example.com/", "https://example.com/"],
      ["https://example.com/", "https://www.example.com/"],
      ["https://example.com/one", "https://example.com/two"],
      ["https://example.com/one", "https://example.com/one/"],
      ["https://example.com/One", "https://example.com/one"],
      ["https://example.com/?id=1", "https://example.com/?id=2"],
      ["https://example.com/", "https://example.com/?"],
      ["https://example.com/?a=1&b=2", "https://example.com/?b=2&a=1"],
      ["https://example.com/#one", "https://example.com/#two"],
      ["https://example.com/", "https://example.com/#"],
      ["https://example.com:8443/", "https://example.com/"],
      ["https://example.com:80/", "https://example.com/"],
      ["https://alice@example.com/", "https://bob@example.com/"],
      ["https://example.com/a%2Fb", "https://example.com/a/b"],
      ["https://example.com/?q=a%26b", "https://example.com/?q=a&b"],
      ["maps://example.com", "maps://example.com/"],
      ["http://[fe80::1%25EN0]/", "http://[fe80::1%25en0]/"],
    ]
  )
  func preservesDistinctLinks(urlStrings: [String]) throws {
    let payloads = try urlStrings.map { string in
      JournalSharePayload(content: .link(try #require(URL(string: string))))
    }

    let result = JournalShareLoadResult(payloads: payloads, warnings: [])
      .removingDuplicateLinks()

    #expect(result.payloads.map(\.id) == payloads.map(\.id))
    #expect(result.payloads.map { $0.cardDraft().text } == urlStrings)
  }

  @Test("Filters equivalent providers across extension items while preserving order")
  func filtersEquivalentURLProvidersAcrossInputItems() async throws {
    let firstURL = try #require(URL(string: "https://graphpaper-tokyo.com"))
    let equivalentURL = try #require(URL(string: "https://graphpaper-tokyo.com/"))
    let distinctURL = try #require(URL(string: "https://graphpaper-tokyo.com/catalog"))
    let firstItem = NSExtensionItem()
    firstItem.attachments = [
      NSItemProvider(object: firstURL as NSURL),
      NSItemProvider(object: "Read this later" as NSString),
    ]
    let secondItem = NSExtensionItem()
    secondItem.attachments = [
      NSItemProvider(object: equivalentURL as NSURL),
      NSItemProvider(object: distinctURL as NSURL),
      NSItemProvider(object: firstURL as NSURL),
    ]

    let result = try await JournalShareContentLoader().load(from: [firstItem, secondItem])

    #expect(result.warnings.isEmpty)
    #expect(
      result.payloads.map { $0.cardDraft().text } == [
        firstURL.absoluteString, "Read this later", distinctURL.absoluteString,
      ])
  }
}
