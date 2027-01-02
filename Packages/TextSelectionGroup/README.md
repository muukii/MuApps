# TextSelectionGroup

iOS 26・macOS 26 以降の SwiftUI で複数のテキストをまとめて選択できる。iOS では長押ししてハンドルを動かし、メニューからコピーする。macOS ではドラッグで選択し、⌘C でコピーする。

```swift
import SwiftUI
import TextSelectionGroup

TextSelectionGroup {
  VStack(alignment: .leading) {
    Text(title).font(.title)
    Label("参考リンク", systemImage: "link")
      .textSelectionDisabled(true)
    Text(summary)
  }
}
```

グループ内の `Text` を宣言順に改行でつなぎ、プレーンテキストとしてコピーする。スクロールする場合はグループを `ScrollView` の内側に置く。

選択から外したいビューに `.textSelectionDisabled(true)` を付ける。上の例ではタイトルから本文まで選択しても「参考リンク」はコピーされず、タイトルと本文の間には改行が1つだけ入る。

`HStack` などに付けると、配下の `Text` と `SelectableText` をまとめて除外できる。`false` は何も変更しないため、親や子の除外指定はそのまま効く。SwiftUI 標準の `.textSelection(.disabled)` とは独立している。

## 文字列の取得と互換性

親が `Text.LayoutKey` から行とグリフの位置を取得する。通常の `Text` は `Mirror` で各行の `_line.nsLine.0` にある `NSTextLineFragment` を読み、行の範囲に対応する文字列を復元する。SwiftUI の非公開の内部構造に依存しているため、OS 更新で取得できなくなる可能性がある。1行でも取得できない場合はその `Text` 全体を除外する。末尾などが省略された `Text` も非表示の文字までコピーしないように除外する。

文字列を明示する場合は、同じグループ内で `SelectableText(title)` や `SelectableText(attributedString)` を併用できる。`TextAttribute` で元の文字列を渡すため、復元に `Mirror` を使わない。こちらは省略表示時も元の全文を保持する。

## 選択操作

iOS ではグループに透明な UIView を重ね、UITextInput で文字位置と選択矩形を返す。ハンドルとメニューは UITextInteraction が管理する。選択対象の文字に重なるリンクやタップ操作との併用は想定していない。

`selectsWordOnTap: true` のときは、重ねた UIView はハンドルへのタッチだけを受け取る。単語のタップと長押しは SwiftUI のコンテンツ側で受けるため、行の `swipeActions` は文字の上からでも始められる。文字以外の場所をタップすると選択を解除する。

macOS では親がドラッグ開始時に TextKit の選択用データソースを組み立て、NSTextSelectionNavigation で文書内の範囲を求める。通常の `Text` の選択色はグループ上で描く。入れ子の横スクロール内でハイライトのクリッピングが必要な場合は、子ビュー内で描画する `SelectableText` を使う。

左から右への横書きで、全項目をレイアウトする構成を想定している。LazyStack の未生成項目、双方向テキスト、選択中の自動スクロールには対応していない。

このディレクトリで `swift test` を実行する。

## 単語選択とメニュー

`TextSelectionGroup(selectsWordOnTap: true, onSelectionChanged: ..., actions: ...)` で、iOS の単語タップと長押しドラッグ、macOS のダブルクリックを有効にできる。選択の有無が変わると `onSelectionChanged` が呼ばれる。

`clearTrigger` の値を変えると選択を解除する。選択のハイライトは `swipeActions` で動いた行に追従しないため、スワイプの表示が始まったときに値を変える。

`SelectableText(value, tag: 42)` のように整数の識別子を付けると、その項目内の選択に対して `actions` に識別子、元の文字列、項目内の UTF-16 範囲が渡る。`TextSelectionAction` の配列を返すと編集メニューに追加される。複数項目をまたぐときは項目固有の操作を表示しない。

複数項目をまたぐ操作は `spanningActions` で指定できる。選択した文字列と、選択に含まれる項目の全文が、それぞれ項目間の改行を保って渡される。
