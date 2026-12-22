import PokerDesignSystem
import SwiftUI
import Testing

@MainActor
struct PokerDesignSystemTests {
  @Test func suitInkAndSymbols() {
    #expect(Suit.heart.ink == Color.ds.cardSuitRed)
    #expect(Suit.diamond.ink == Color.ds.cardSuitRed)
    #expect(Suit.club.ink == Color.ds.cardInk)
    #expect(Suit.spade.ink == Color.ds.cardInk)
    #expect(Set(Suit.allCases.map(\.symbol)).count == 4)
  }

  @Test func renderedCardSizes() {
    for (size, width, height) in [
      (PlayingCardView.Size.board, 72, 100), (.hand, 105, 144), (.mini, 26, 40),
    ] {
      for card in [
        PlayingCardView(rank: "10", suit: .diamond, size: size, isDimmed: true),
        PlayingCardView(back: size),
      ] {
        let image = ImageRenderer(content: card).cgImage
        #expect(image?.width == width)
        #expect(image?.height == height)
      }
    }
  }

  @Test func buttonHeights() {
    for height in [DS.Size.button, DS.Size.buttonLarge] {
      let button = Button("Call 50k") {}
        .buttonStyle(DSButtonStyle(kind: .outline, height: height)).frame(width: 160)
      #expect(ImageRenderer(content: button).cgImage?.height == Int(height))
    }
  }

  @Test func seatHeightIsStableAcrossStates() {
    let waiting = PlayerSeat(name: "Neo", balance: "5m") {
      Circle()
    } detail: {
      EmptyView()
    }
    let acting = PlayerSeat(name: "Neo", balance: "5m", state: .acting, isDealer: true) {
      Circle()
    } detail: {
      BetPill(amount: "25k")
    }
    let height = ImageRenderer(content: waiting.frame(width: 72)).cgImage?.height
    #expect(height != nil)
    #expect(height == ImageRenderer(content: acting.frame(width: 72)).cgImage?.height)
  }

  @Test func touchTargetsRespectMinimumHeight() {
    let button = Button("Call") {}
      .buttonStyle(DSButtonStyle(height: 20))
      .frame(width: 120)
    let slider = TickSlider("Buy-in", value: .constant(35), in: 10...50)
      .frame(width: 240)
    #expect((ImageRenderer(content: button).cgImage?.height ?? 0) >= 44)
    #expect((ImageRenderer(content: slider).cgImage?.height ?? 0) >= 44)
  }
}
