# PokerDesignSystem

iOS 26.1 / macOS 26.0 以降向けの SwiftUI 静的フレームワーク。利用するアプリの
`Project.swift` の dependencies に `.project(target: "PokerDesignSystem", path: "../../../Shared")`（`Experiments/` からは `"../../Shared"`）
を追加し、Tuist で再生成する。既存の MuDesignSystem への依存はない。

```swift
import PokerDesignSystem
import SwiftUI

struct DealView: View {
  let nextHand: () -> Void

  var body: some View {
    VStack(spacing: DS.Space.s24) {
      HandPanel(
        PlayingCardView(rank: "A", suit: .spade, size: .hand),
        PlayingCardView(rank: "10", suit: .heart, size: .hand)
      )
      Button("Next hand", action: nextHand)
        .buttonStyle(DSButtonStyle(height: DS.Size.buttonLarge))
    }
    .padding(.horizontal, DS.Space.screen)
    .background(Color.ds.bgBase)
  }
}
```

- `Color.ds` と `Font.ds` は固定のダーク配色とシステムフォント。寸法は pt 単位。
- `PlayingCardView(back: .board)` は裏面専用。表面の情報を必要としない。
- `PlayerSeat` の状態、残り時間の割合、金額の整形、操作の有効・無効は利用側で決める。
  `DSButtonStyle(kind: .outline)` は見た目を指定するため、操作できないときは `.disabled(true)` も指定する。
- `TickSlider` は指定範囲の整数を選択する。表示単位への変換は利用側で行う。
- `Gallery.swift` の Storybook では Home の Start game からテーブルに進み、標準の戻る操作で戻れる。
  Shop と Profile はタブで切り替える。資料の寸法は推定値で、
  見本が空白の部品は記述に基づく。アバターや商品画像は View として利用側から渡す。
  Preview の数値と図柄は表示例。

## 画面を組むときの原則

テーブルでは手札とボードを見て次の手を選ぶ。Buy-in では金額を決めてゲームを開始する。
各画面の主操作は一つに絞り、白い塗りを使う。手番外の操作は outline と disabled を組み合わせる。
残高や役名は画面内に置き、補助情報は一段下げる。Gallery は部品の見本を集めたもの。

- **構造**　アプリ側の NavigationStack、TabView、sheet、toolbar、ScrollView に遷移と操作を任せる。
  ナビゲーションとタブは常にシステム標準を使い、独自バーや戻るボタンを設けない。
  DSSheet はシートの内容を描画する。戻る操作、シートの閉じ方、
  iPad・Mac のサイドバーやキーボード操作はホストで維持する。標準部品を置き換える場合は、
  利用者の利点と失われる操作、その代替をレビューに記す。
- **寸法**　Tokens.swift を正とする。画面端の余白は親が一度だけ適用し、原則4pt刻み。
  資料の14ptグリッド、30ptの手札の重なり、タイル内の2pt、ベットの左右10ptは専用値。
  対応する入れ子の面は連続曲線で、内側の半径は外側からインセットを引き、最小0。
  手札は独立したカードで、重なったときだけ影を使う。
- **文字と色**　本文の書体は一画面3種類までを目安にする。カードの図柄と金額は専用書体で区別する。
  拡大時は横並びを縦に切り替え、金額と操作名を省略しない。黒い盤面に白い数字とカードを置き、
  強調色は通貨、状態、スートなどの意味に限定する。色・透明度に加えて形や読み上げで状態を伝える。
- **操作**　タッチ領域は44pt四方以上とし、行やタイルは全体を Button のラベルにする。
  Buy-in は現在値 → 操作中に整数単位で更新 → 指を離した位置で確定。途中で逆方向へ動かしても
  そのまま追従する。選択額と読み上げの単位を揃える。新しい動きは途中入力を受け付け、
  Reduce Motion 時は移動を抑える。調整用の操作や見本は DEBUG 内に置く。

### 変更時の確認

1. 標準幅と狭幅、文字サイズ最小・最大、ライト・ダークで主操作と数値の欠けを確認する。
2. 実機で連打、途中での反転、スクロール、戻る操作、シートの閉じ方、VoiceOver を確認する。
   iPad・Mac では幅変更、ポインタ、キーボードも確認する。
3. ui-design の check_swift_ui.py と PokerDesignSystemTests を実行する。
   静止画、ビルド、実機操作の結果を区別し、未確認の項目も残す。
