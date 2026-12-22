import SwiftUI

public enum Suit: String, CaseIterable, Sendable {
  case spade, heart, club, diamond

  public var symbol: String { "suit.\(rawValue).fill" }

  public var ink: Color {
    switch self {
    case .heart, .diamond: Color.ds.cardSuitRed
    case .club, .spade: Color.ds.cardInk
    }
  }
}

public struct PlayingCardView: View {
  public enum Size: Sendable {
    case mini, board, hand

    public var dimensions: CGSize {
      switch self {
      case .mini: DS.Size.cardMini
      case .board: DS.Size.card
      case .hand: DS.Size.cardLarge
      }
    }

    fileprivate var layout: (radius: CGFloat, font: Font, symbol: CGFloat, x: CGFloat, y: CGFloat) {
      switch self {
      case .mini: (DS.Radius.mini, .ds.caption, 10, 4, 3)
      case .board: (DS.Radius.card, .ds.cardRank, 18, 11, 10)
      case .hand: (DS.Radius.cardLarge, .ds.cardRankLarge, 26, 18, 16)
      }
    }
  }

  private let face: (rank: String, suit: Suit)?
  private let size: Size
  private let isDimmed: Bool

  public init(rank: String, suit: Suit, size: Size = .board, isDimmed: Bool = false) {
    face = (rank, suit)
    self.size = size
    self.isDimmed = isDimmed
  }

  public init(back size: Size = .board) {
    face = nil
    self.size = size
    isDimmed = false
  }

  public var body: some View {
    let layout = size.layout
    let shape = RoundedRectangle(cornerRadius: layout.radius, style: .continuous)
    Group {
      if let face {
        VStack(alignment: .leading, spacing: 0) {
          Text(face.rank).font(layout.font).lineLimit(1).minimumScaleFactor(0.2)
          Spacer(minLength: 0)
          Image(systemName: face.suit.symbol)
            .resizable()
            .scaledToFit()
            .frame(width: layout.symbol, height: layout.symbol)
        }
        .padding(.horizontal, layout.x)
        .padding(.vertical, layout.y)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(face.suit.ink)
        .background(Color.ds.cardFace, in: shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(face.rank) of \(face.suit.rawValue)s")
        .accessibilityValue(isDimmed ? "Outside best hand" : "")
      } else {
        shape.fill(Color.ds.cardBack)
          .overlay {
            shape.strokeBorder(Color.ds.cardBackLine, lineWidth: DS.Border.cardBack)
            Image(systemName: "suit.club").foregroundStyle(Color.ds.cardBackLine)
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("Face down")
      }
    }
    .frame(width: size.dimensions.width, height: size.dimensions.height)
    .opacity(isDimmed ? DS.Opacity.cardDim : 1)
  }
}

public struct HandLabel: View {
  private let title: String

  public init(_ title: String) { self.title = title }

  public var body: some View {
    Text(title).font(.ds.callout)
      .foregroundStyle(Color.ds.textOnLight)
      .padding(.horizontal, DS.Space.s12).padding(.vertical, DS.Space.s4)
      .background(Color.ds.cardFace, in: Capsule())
  }
}

public struct HandPanel: View {
  private let first: PlayingCardView
  private let second: PlayingCardView

  public init(_ first: PlayingCardView, _ second: PlayingCardView) {
    self.first = first
    self.second = second
  }

  public var body: some View {
    HStack(spacing: -DS.Space.handOverlap) {
      first
      second.compositingGroup().shadow(
        color: DS.Shadow.cardStack.color, radius: DS.Shadow.cardStack.radius, x: DS.Shadow.cardStack.x
      )
    }
    .padding(DS.Space.s16)
    .frame(maxWidth: .infinity)
    .overlay {
      RoundedRectangle(cornerRadius: DS.Radius.tile, style: .continuous)
        .strokeBorder(Color.ds.stroke, lineWidth: DS.Border.control)
    }
  }
}
