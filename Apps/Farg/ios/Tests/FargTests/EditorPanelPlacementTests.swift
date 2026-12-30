import CoreGraphics
import Testing

@testable import Farg

@Suite("Editor panel placement")
struct EditorPanelPlacementTests {

  @Test
  func onlyAWideLandscapeSpacePutsThePanelBesideTheVideo() {
    let phone = CGSize(width: 390, height: 640)
    let closedDuo = CGSize(width: 366, height: 555)
    let openDuo = CGSize(width: 861, height: 536)
    let tallAndWide = CGSize(width: 800, height: 1000)

    #expect(EditorPanelPlacement(size: phone) == .below)
    #expect(EditorPanelPlacement(size: closedDuo) == .below)
    #expect(EditorPanelPlacement(size: openDuo) == .beside)
    #expect(EditorPanelPlacement(size: tallAndWide) == .below)
  }
}
