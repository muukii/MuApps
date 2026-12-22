import SwiftUI

public struct StatPill: View {
  private let title: String
  private let value: String

  public init(_ title: String, value: String) {
    self.title = title
    self.value = value
  }

  public var body: some View {
    HStack(spacing: DS.Space.s12) {
      Text(title).foregroundStyle(Color.ds.textSecondary)
      Text(value).monospacedDigit().foregroundStyle(Color.ds.textPrimary)
    }
    .font(.ds.body).padding(.horizontal, DS.Space.s16).frame(minHeight: 44)
    .background(Color.ds.surface1, in: Capsule())
    .accessibilityElement(children: .combine)
  }
}

public struct LeaderboardRow<Avatar: View>: View {
  private let rank: Int
  private let name: String
  private let score: String
  private let isVerified: Bool
  private let avatar: Avatar

  public init(rank: Int, name: String, score: String, isVerified: Bool = false, @ViewBuilder avatar: () -> Avatar) {
    self.rank = rank
    self.name = name
    self.score = score
    self.isVerified = isVerified
    self.avatar = avatar()
  }

  public var body: some View {
    HStack(spacing: DS.Space.s12) {
      Text(String(rank)).font(.ds.numberMedium).foregroundStyle(Color.ds.textSecondary)
      avatar.frame(width: DS.Size.avatar, height: DS.Size.avatar).clipShape(Circle())
      Text(name).font(.ds.body)
      if isVerified {
        Image(systemName: "checkmark.seal.fill").foregroundStyle(Color.ds.accentVerified)
          .accessibilityLabel("Verified")
      }
      Spacer()
      Text(score).font(.ds.numberMedium)
    }
    .foregroundStyle(Color.ds.textPrimary)
    .accessibilityElement(children: .combine)
  }
}

public struct PromoBanner<Action: View>: View {
  private let title: String
  private let subtitle: String
  @Environment(\.dynamicTypeSize) private var typeSize
  private let action: Action

  public init(_ title: String, subtitle: String, @ViewBuilder action: () -> Action) {
    self.title = title
    self.subtitle = subtitle
    self.action = action()
  }

  public var body: some View {
    let layout = typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading))
      : AnyLayout(HStackLayout())
    layout {
      VStack(alignment: .leading, spacing: DS.Space.s4) {
        Text(title).font(.ds.body).foregroundStyle(Color.ds.textPrimary)
        Text(subtitle).font(.ds.callout).foregroundStyle(Color.ds.textSecondary)
      }
      if !typeSize.isAccessibilitySize { Spacer() }
      action.fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
    }
    .padding(DS.Space.s16)
    .background(Color.ds.surface1, in: .rect(cornerRadius: DS.Radius.tile, style: .continuous))
  }
}
