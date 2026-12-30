import CoreGraphics
import Testing

@testable import Farg

@Suite("Editor region layout")
struct EditorRegionLayoutTests {

  private let phone = CGSize(width: 390, height: 640)
  private let closedDuo = CGSize(width: 366, height: 555)
  private let openDuo = CGSize(width: 861, height: 536)

  @Test
  func onlyAWideLandscapeSpacePutsThePanelBesideTheVideo() {
    #expect(EditorPanelPlacement(size: phone) == .below)
    #expect(EditorPanelPlacement(size: closedDuo) == .below)
    #expect(EditorPanelPlacement(size: openDuo) == .beside)
    #expect(EditorPanelPlacement(size: CGSize(width: 800, height: 1000)) == .below)
  }

  @Test
  func besideGivesTheVideoTheFullHeightAboveTheFilmstrip() {
    let frames = frames(in: openDuo, isPanelExpanded: false)

    #expect(frames.video.height == openDuo.height - 54)
    #expect(frames.filmstrip.maxY == openDuo.height)
    #expect(frames.panel.height == openDuo.height)
    #expect(frames.panel.minX == frames.video.maxX)
    #expect(frames.panel.maxX == openDuo.width)
  }

  @Test
  func belowSharesTheHeightLeftByTheFilmstrip() {
    let frames = frames(in: phone, isPanelExpanded: false)

    #expect(frames.video.height == frames.panel.height)
    #expect(frames.panel.maxY == phone.height)
  }

  @Test
  func anExpandedListLeavesTheVideoInView() {
    let frames = frames(in: closedDuo, isPanelExpanded: true)

    #expect(frames.panel.height == closedDuo.height * 0.6)
    #expect(frames.video.height > 120)
  }

  private func frames(
    in size: CGSize,
    isPanelExpanded: Bool
  ) -> EditorRegionLayout.Frames {
    EditorRegionLayout(
      placement: EditorPanelPlacement(size: size),
      isPanelExpanded: isPanelExpanded
    )
    .frames(in: size) { _ in isPanelExpanded ? 0 : 54 }
  }
}
