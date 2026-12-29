#if os(iOS)
import XCTest

/// Exercises Verse's iPad and hardware-keyboard behavior.
///
/// The tests drive whatever history the simulator already has; on an empty
/// install they add the demo video first. Layout screenshots are kept as test
/// report attachments for review.
final class AdaptiveLayoutUITests: XCTestCase {

  override func setUp() {
    continueAfterFailure = false
  }

  override func tearDown() {
    XCUIDevice.shared.orientation = .portrait
  }

  @MainActor
  func testSettingsShowsSyncAndTranscriptionOnIPad() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    let app = XCUIApplication()
    app.launch()
    let settings = app.buttons["Settings"]
    XCTAssertTrue(settings.waitForExistence(timeout: 10))
    settings.tap()
    let done = app.buttons["Done"]
    XCTAssertTrue(done.waitForExistence(timeout: 5))
    captureOrientations(named: "Settings")
    XCTAssertTrue(app.staticTexts["iCloud Library"].isHittable)
    XCTAssertTrue(app.switches["Auto-Transcribe"].isHittable)
    done.tap()
    XCTAssertTrue(settings.waitForExistence(timeout: 5))
  }

  @MainActor
  func testHomeAndPlayerAcrossOrientations() throws {
    let app = XCUIApplication()
    app.launch()

    try openPlayer(in: app) {
      captureOrientations(named: "Home")
    }
    captureOrientations(named: "Player")
  }

  @MainActor
  func testKeyboardShortcutsDrivePlayer() throws {
    let app = XCUIApplication()
    app.launch()

    try openPlayer(in: app)

    app.typeKey("b", modifierFlags: [.command, .option])
    XCTAssertTrue(app.navigationBars["Bookmarks"].waitForExistence(timeout: 5))
  }

  // MARK: - Helpers

  /// Opens the first History item, running `onHome` while Home is visible.
  @MainActor
  private func openPlayer(
    in app: XCUIApplication,
    onHome: () -> Void = {}
  ) throws {
    let demoButton = app.buttons["Try Demo Video"]
    if demoButton.waitForExistence(timeout: 3) {
      demoButton.tap()
    }

    let hidePlayerButton = app.buttons.matching(
      NSPredicate(format: "label CONTAINS 'Hide Player'")
    ).firstMatch
    if hidePlayerButton.waitForExistence(timeout: 3) {
      return
    }

    XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: 10))
    onHome()

    // Section headers are cells too, so open the row right after the
    // History header.
    let cells = app.collectionViews.firstMatch.cells
    let historyHeaderIndex = try XCTUnwrap(
      (0..<cells.count).first { cells.element(boundBy: $0).staticTexts["History"].exists }
    )
    cells.element(boundBy: historyHeaderIndex + 1).tap()
    XCTAssertTrue(hidePlayerButton.waitForExistence(timeout: 10))
  }

  @MainActor
  private func captureOrientations(named name: String) {
    let orientations: [(UIDeviceOrientation, String)] = [
      (.portrait, "Portrait"),
      (.landscapeLeft, "Landscape"),
    ]
    for (orientation, label) in orientations {
      XCUIDevice.shared.orientation = orientation
      // Let the rotation animation and the follow-up layout pass settle.
      Thread.sleep(forTimeInterval: 1.5)
      let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      attachment.name = "\(name)-\(label)"
      attachment.lifetime = .keepAlways
      add(attachment)
    }
    XCUIDevice.shared.orientation = .portrait
  }
}
#endif
