import Foundation
import JournalVault
import Testing

@testable import JournalIntents

struct JournalCaptureRequestTests {
  @Test
  func removedSuggestionModeRemainsUnresolvedWhenRoutingLegacySelection() async {
    let requestCenter = JournalCaptureRequestCenter()
    let destination = VaultID()
    let removedMode = JournalCaptureMode(rawValue: "suggestion")

    requestCenter.submit(
      JournalCaptureRequest(vaultID: destination, mode: removedMode)
    )

    var requests = requestCenter.requests().makeAsyncIterator()
    let request = await requests.next()
    #expect(request?.vaultID == destination)
    #expect(request?.mode == nil)
  }

  #if os(iOS)
    @Test
    @MainActor
    func defaultQuickCaptureStillOpensTextAndUnresolvedModeHasNoFallback() {
      if #available(iOS 26.0, *) {
        #expect(OpenJournalCaptureIntent().mode == .text)
        #expect(OpenJournalCaptureIntent(mode: nil).mode == nil)
      }
    }
  #endif
}
