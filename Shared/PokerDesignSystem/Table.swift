import SwiftUI

public struct BetPill: View {
  private let amount: String

  public init(amount: String) { self.amount = amount }

  public var body: some View {
    Text(amount).font(.ds.bet).foregroundStyle(Color.ds.accentYellow)
      .padding(.horizontal, DS.Space.betInset)
      .frame(minHeight: 22)
      .background(Color.ds.surface1, in: Capsule())
      .accessibilityLabel("Bet \(amount)")
  }
}

public struct TimerRing: View {
  private let progress: Double

  public init(progress: Double) {
    self.progress = min(1, max(0, progress))
  }

  public var body: some View {
    let ring = Circle().inset(by: DS.Border.control / 2)
    ring.stroke(Color.ds.strokeDivider, lineWidth: DS.Border.control)
      .overlay {
        ring.trim(from: 0, to: progress)
          .stroke(Color.ds.accentGreen, style: StrokeStyle(lineWidth: DS.Border.control, lineCap: .round))
          .rotationEffect(.degrees(-90))
      }
      .accessibilityElement()
      .accessibilityLabel("Time remaining")
      .accessibilityValue(progress.formatted(.percent))
  }
}

public struct PlayerSeat<Avatar: View, Detail: View>: View {
  public enum State: Sendable {
    case waiting, acting, folded
  }

  private let name: String
  private let balance: String
  private let state: State
  private let isDealer: Bool
  private let avatar: Avatar
  private let detail: Detail

  public init(
    name: String, balance: String, state: State = .waiting, isDealer: Bool = false,
    @ViewBuilder avatar: () -> Avatar, @ViewBuilder detail: () -> Detail
  ) {
    self.name = name
    self.balance = balance
    self.state = state
    self.isDealer = isDealer
    self.avatar = avatar()
    self.detail = detail()
  }

  public var body: some View {
    VStack(spacing: DS.Space.s4) {
      Image(systemName: "arrowtriangle.down.fill").resizable().scaledToFit().frame(width: DS.Space.s8, height: DS.Space.s8)
        .opacity(isActing ? 1 : 0).accessibilityHidden(true)
      avatar.frame(width: DS.Size.avatar, height: DS.Size.avatar)
        .clipShape(Circle())
        .overlay(alignment: .bottomTrailing) {
          if isDealer {
            Text("D").font(.ds.caption.bold()).foregroundStyle(Color.ds.textOnLight)
              .frame(width: 18, height: 18).background(Color.ds.dealerBadge, in: Circle())
              .accessibilityLabel("Dealer")
          }
        }
      Text(name).font(.ds.caption)
      Text(balance).font(.ds.numberMedium).foregroundStyle(Color.ds.textSecondary)
      ZStack {
        Color.clear.frame(width: 1, height: DS.Size.cardMini.height)
        detail
      }
    }
    .multilineTextAlignment(.center)
    .foregroundStyle(Color.ds.textPrimary)
    .opacity(isFolded ? DS.Opacity.folded : 1)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(isFolded ? "Folded" : (isActing ? "Current turn" : "Waiting"))
  }

  private var isActing: Bool {
    if case .acting = state { return true }
    return false
  }

  private var isFolded: Bool {
    if case .folded = state { return true }
    return false
  }
}
