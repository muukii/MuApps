import SwiftUI

#if DEBUG
  struct TablePreview: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    private var board: some View {
      HStack(spacing: 0) {
        PlayingCardView(rank: "K", suit: .club)
        PlayingCardView(rank: "6", suit: .heart, isDimmed: true)
        PlayingCardView(rank: "4", suit: .heart, isDimmed: true)
        PlayingCardView(rank: "A", suit: .club)
        PlayingCardView(rank: "9", suit: .club)
      }
    }

    var body: some View {
      let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 0))
      VStack(spacing: DS.Space.s24) {
        row {
          ForEach(["Tori", "Neo", "Eli", "Gary", "Kara"], id: \.self) { name in
            PlayerSeat(
              name: name, balance: name == "Kara" ? "912" : "4.97m",
              state: name == "Gary" ? .acting : (name == "Kara" ? .folded : .waiting),
              isDealer: name == "Tori"
            ) {
              Circle().fill(Color.ds.surface1).overlay(Text(String(name.prefix(1))))
                .overlay { if name == "Gary" { TimerRing(progress: 0.7) } }
            } detail: {
              switch name {
              case "Neo": BetPill(amount: "25k")
              case "Eli": BetPill(amount: "50k")
              case "Kara": PokerIcon.reveal.image
              default: EmptyView()
              }
            }
            .frame(maxWidth: .infinity)
          }
        }

        let width = DS.Size.card.width * 5
        GeometryReader { proxy in
          board
            .fixedSize()
            .scaleEffect(proxy.size.width / width, anchor: .topLeading)
        }
        .aspectRatio(width / DS.Size.card.height, contentMode: .fit)
        .frame(maxWidth: width)

        HandLabel("Flush")
        Text("75k").font(.ds.numberLarge).foregroundStyle(Color.ds.textPrimary)
        let actions = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        actions {
          Button("Fold") {}.buttonStyle(DSButtonStyle(kind: .outline))
          Button("Call 50k") {}.buttonStyle(DSButtonStyle(kind: .filled))
          Button("Raise") {}.buttonStyle(DSButtonStyle())
        }
        HandPanel(
          PlayingCardView(rank: "3", suit: .club, size: .hand),
          PlayingCardView(rank: "6", suit: .club, size: .hand)
        )
      }
      .padding(DS.Space.screen)
      .background(Color.ds.bgBase)
    }
  }

  struct ShopPreview: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
      VStack(spacing: DS.Space.s24) {
        CurrencyHeader(chips: "4.97m", gems: "128")
        BalanceDisplay("3,989,003", caption: "Balance")
        SectionLabel("Chips")
        let tiles = typeSize.isAccessibilitySize
          ? AnyLayout(VStackLayout(spacing: DS.Space.gridGap))
          : AnyLayout(HStackLayout(spacing: DS.Space.gridGap))
        tiles {
          ForEach([("100K", "120円"), ("500K", "600円"), ("1M", "1,200円")], id: \.0) { amount, price in
            DSTile(title: amount, subtitle: price, subtitleColor: Color.ds.accentGold) {
              Image(systemName: "circle.grid.3x3.fill").font(.largeTitle).foregroundStyle(Color.ds.accentGold)
            }
          }
        }
      }
      .padding(DS.Space.screen)
      .background(Color.ds.bgBase)
    }
  }

  struct ProfilePreview: View {
    var body: some View {
      VStack(spacing: DS.Space.s24) {
        StatPill("Friends", value: "0")
        LeaderboardRow(rank: 1, name: "Tori", score: "5m", isVerified: true) {
          Circle().fill(Color.ds.surface1).overlay(Text("T"))
        }
        PromoBanner("Add your first friend", subtitle: "Play at the same table") {
          Label("Add", systemImage: PokerIcon.addFriend.rawValue)
            .padding(DS.Space.s12).foregroundStyle(Color.ds.textOnLight)
            .background(Color.ds.textPrimary, in: Capsule())
        }
      }
      .padding(DS.Space.screen)
      .background(Color.ds.bgBase)
    }
  }

  struct HomePreview: View {
    @State private var buyIn = 35

    private var amount: String {
      "\((Double(buyIn) / 10).formatted(.number.precision(.fractionLength(1))))M"
    }

    var body: some View {
      VStack(spacing: DS.Space.s24) {
        ModeCard("Cash game", background: Color.ds.modeLavender) {
          HStack(spacing: -4) {
            PlayingCardView(rank: "J", suit: .club, size: .mini)
            PlayingCardView(rank: "8", suit: .spade, size: .mini)
          }
        }
        DSSheet {
          BalanceDisplay(amount, caption: "Buy-in")
          TickSlider("Buy-in", value: $buyIn, in: 10...50)
            .accessibilityValue(amount)
          NavigationLink("Start game") {
            ScrollView { TablePreview() }
              .background(Color.ds.bgBase)
              .navigationTitle("25k / 50k")
          }
          .buttonStyle(DSButtonStyle(height: DS.Size.buttonLarge))
        }
      }
      .padding(DS.Space.screen)
      .background(Color.ds.bgBase)
    }
  }

  struct PokerGallery: View {
    var body: some View {
      TabView {
        Tab("Home", systemImage: PokerIcon.home.rawValue) {
          NavigationStack {
            ScrollView { HomePreview() }
              .background(Color.ds.bgBase)
              .navigationTitle("Home")
          }
        }
        Tab("Shop", systemImage: PokerIcon.shop.rawValue) {
          NavigationStack {
            ScrollView { ShopPreview() }
              .background(Color.ds.bgBase)
              .navigationTitle("Shop")
          }
        }
        Tab("Profile", systemImage: PokerIcon.profile.rawValue) {
          NavigationStack {
            ScrollView { ProfilePreview() }
              .background(Color.ds.bgBase)
              .navigationTitle("Profile")
          }
        }
      }
      .preferredColorScheme(.dark)
    }
  }

  #Preview("Storybook") { PokerGallery() }
  #Preview("Table") { ScrollView { TablePreview() }.frame(width: 402) }
  #Preview("Compact") {
    ScrollView { TablePreview() }
      .frame(width: 320)
      .dynamicTypeSize(.xSmall)
      .preferredColorScheme(.light)
  }
  #Preview("Accessibility") {
    ScrollView {
      TablePreview()
      HomePreview()
      ShopPreview()
      ProfilePreview()
    }
    .frame(width: 320)
    .dynamicTypeSize(.accessibility5)
    .preferredColorScheme(.dark)
  }
  #Preview("Shop") { ScrollView { ShopPreview() }.frame(width: 402) }
#endif
