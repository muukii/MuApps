import SwiftUI

public struct BalanceDisplay: View {
  private let amount: String
  private let caption: String

  public init(_ amount: String, caption: String) {
    self.amount = amount
    self.caption = caption
  }

  public var body: some View {
    VStack(spacing: DS.Space.s4) {
      Text(amount).font(.ds.displayBalance).foregroundStyle(Color.ds.textPrimary)
        .lineLimit(1)
        .minimumScaleFactor(0.35)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
      Text(caption).font(.ds.body).foregroundStyle(Color.ds.textSecondary)
    }
    .accessibilityElement(children: .combine)
  }
}

public struct CurrencyHeader: View {
  private let chips: String
  private let gems: String

  public init(chips: String, gems: String) {
    self.chips = chips
    self.gems = gems
  }

  public var body: some View {
    HStack(spacing: DS.Space.s20) {
      Text(chips).foregroundStyle(Color.ds.accentGold).accessibilityLabel("\(chips) chips")
      Text(gems).foregroundStyle(Color.ds.accentBlue).accessibilityLabel("\(gems) gems")
    }
    .font(.ds.numberMedium)
  }
}

public struct SectionLabel: View {
  private let title: String

  public init(_ title: String) { self.title = title }

  public var body: some View {
    Text(title).font(.ds.overline).textCase(.uppercase).tracking(1.7)
      .foregroundStyle(Color.ds.textSecondary).accessibilityAddTraits(.isHeader)
  }
}

public struct DSTile<Art: View>: View {
  private let title: String
  private let subtitle: String
  private let subtitleColor: Color
  private let art: Art

  public init(
    title: String, subtitle: String, subtitleColor: Color = Color.ds.textSecondary,
    @ViewBuilder art: () -> Art
  ) {
    self.title = title
    self.subtitle = subtitle
    self.subtitleColor = subtitleColor
    self.art = art()
  }

  public var body: some View {
    VStack(spacing: DS.Space.tileLabels) {
      art.frame(width: 56, height: 56).padding(.bottom, DS.Space.s12)
      Text(title).font(.ds.title).foregroundStyle(Color.ds.textPrimary)
      Text(subtitle).font(.ds.body).foregroundStyle(subtitleColor)
    }
    .multilineTextAlignment(.center)
    .monospacedDigit()
    .frame(maxWidth: .infinity, minHeight: DS.Size.tileHeight)
    .background(Color.ds.surface1, in: .rect(cornerRadius: DS.Radius.tile, style: .continuous))
    .accessibilityElement(children: .combine)
  }
}

public struct ModeCard<Art: View, Background: ShapeStyle>: View {
  private let title: String
  private let background: Background
  private let art: Art

  public init(_ title: String, background: Background, @ViewBuilder art: () -> Art) {
    self.title = title
    self.background = background
    self.art = art()
  }

  public var body: some View {
    HStack {
      Text(title).font(.ds.titleMode).foregroundStyle(Color.ds.textOnLight)
      Spacer()
      art
    }
    .padding(DS.Space.s24)
    .background(background, in: .rect(cornerRadius: DS.Radius.mode, style: .continuous))
  }
}

public struct DSSheet<Content: View>: View {
  private let content: Content

  public init(@ViewBuilder content: () -> Content) { self.content = content() }

  public var body: some View {
    VStack(spacing: DS.Space.s24) {
      Capsule().fill(Color.ds.handle).frame(width: 40, height: 5)
      content
    }
    .frame(maxWidth: .infinity)
    .padding(.horizontal, DS.Space.screen)
    .padding(.top, DS.Space.s12).padding(.bottom, DS.Space.s32)
    .foregroundStyle(Color.ds.textPrimary)
    .background(Color.ds.surface2, in: .rect(cornerRadius: DS.Radius.sheet, style: .continuous))
  }
}
