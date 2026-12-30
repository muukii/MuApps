#if os(macOS)
import XCTest

/// Exercises the native macOS app: Home selection, opening an item, the
/// Playback menu, and its keyboard shortcuts.
///
/// The test drives whatever history the Mac already has; on an empty install
/// it adds the demo video first. Window screenshots are kept as test report
/// attachments for review.
final class MacAppUITests: XCTestCase {

  override func setUp() {
    continueAfterFailure = false
  }

  @MainActor
  func testHomePlayerMenusAndShortcuts() throws {
    let app = XCUIApplication()
    app.launch()

    let window = app.windows.firstMatch
    XCTAssertTrue(window.waitForExistence(timeout: 10))

    let demoButton = app.buttons["Try Demo Video"]
    if demoButton.waitForExistence(timeout: 3) {
      demoButton.click()
    }

    let hidePlayerButton = app.buttons.matching(
      NSPredicate(format: "label CONTAINS 'Hide Player'")
    ).firstMatch

    if !hidePlayerButton.waitForExistence(timeout: 3) {
      XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: 10))
      capture(window, named: "Mac-Home")

      // Rows are plain on macOS: a click selects and a double-click opens.
      // Section headers are rows too, so open the one after History.
      let rows = app.outlines.firstMatch.exists
        ? app.outlines.firstMatch.cells
        : app.tables.firstMatch.cells
      let historyHeaderIndex = try XCTUnwrap(
        (0..<rows.count).first { rows.element(boundBy: $0).staticTexts["History"].exists }
      )
      rows.element(boundBy: historyHeaderIndex + 1).doubleClick()
      XCTAssertTrue(hidePlayerButton.waitForExistence(timeout: 10))
    }

    Thread.sleep(forTimeInterval: 2)
    capture(window, named: "Mac-Player")

    // The Playback menu is enabled while a player is open.
    let playbackMenu = app.menuBars.menuBarItems["Playback"]
    XCTAssertTrue(playbackMenu.exists)
    playbackMenu.click()
    let playPause = app.menuBars.menuItems["Play/Pause"]
    XCTAssertTrue(playPause.waitForExistence(timeout: 3))
    XCTAssertTrue(playPause.isEnabled)
    capture(XCUIScreen.main, named: "Mac-PlaybackMenu")
    app.typeKey(.escape, modifierFlags: [])

    // Option-Command-B opens the bookmark list.
    app.typeKey("b", modifierFlags: [.command, .option])
    XCTAssertTrue(app.staticTexts["No Bookmarks"].waitForExistence(timeout: 5)
      || app.sheets.firstMatch.waitForExistence(timeout: 1))
    capture(window, named: "Mac-Bookmarks")
  }

  @MainActor
  private func capture(_ element: some XCUIScreenshotProviding, named name: String) {
    let attachment = XCTAttachment(screenshot: element.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
#endif
