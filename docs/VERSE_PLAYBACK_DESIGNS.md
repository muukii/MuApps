# Verse — 再生コントロールのデザイン探索

## 目的と範囲

字幕を読みながら、短い区間を繰り返して学習するための操作を比較する。
対象は `PlayerView` の bottom safe-area inset にある `PlayerControls`。
小さな `Components/PlaybackControl.swift` ではない。

**4案は未選択のプロトタイプ。本番の画面・起動経路・`PlayerModel` は変更しない。**
実装は `Apps/Verse/Components/PlaybackControlDesigns.swift` の `#if DEBUG` 内に限定する。
外部依存、永続化、実メディア、通信、CloudKit、課金処理を起動しない。

## 比較条件

- 同じローカル状態：02:16 / 08:42、再生中、1×、ループOFF、A/B未設定。
- 同じ操作：シーク、前後の字幕、±3秒、再生/一時停止、速度、ループ、A–B設定。
- 長押しメニュー：シーク方式の変更（3/5/10/15/30秒・字幕）、Step Mode。
- シークは0〜尺に制限。A < Bを維持し、区間を0.25秒単位で調整・クリア可能。
- シークはVoiceOverの調整アクションからも操作可能。ボタンは44pt以上。
- Accessibility Dynamic Typeでは再生ボタン・シーク群、補助操作を縦方向へ組み替える。
- 拡張操作の展開はReduce Motionを尊重する。
- Light / Dark、通常 / アクセシビリティ文字サイズのPreviewを用意する。

操作できるのは**ローカルのUI状態**。実際のメディア再生、再生中の時間進行、
字幕同期、自動停止、ループ再生、バックグラウンド動作はこのプロトタイプの対象外。
本番のリングスライダーは実装せず、A/Bの比較操作は±0.25秒ボタンで代替する。

## 4つの仮説

| ID | 案 | 変えるもの | 見るべきトレードオフ |
| --- | --- | --- | --- |
| 01 | Focus | 大きい赤い再生ボタンと単一の面。補助操作は区切り線の下 | 再生の見つけやすさとパネルの存在感 |
| 02 | Rail | 面を取り払い、薄い横長カプセルにトランスポートを集約 | 字幕を邪魔しない軽さと補助操作の視認性 |
| 03 | Studio | 暗いコンソール、拡大した時間表示、下段の補助操作 | 区間学習への集中と字幕画面とのコントラスト |
| 04 | Split | タイムライン、トランスポート、個別の補助カプセルを分離 | 操作のまとまりの理解と浮遊感 |

色だけの差分や、全組み合わせの水増しはしない。どれを採用するかは未決定。
再生位置の赤色は既存の `ProgressSection` に合わせる。探索内の面・余白は
製品用の新しい共通トークンではない。

## 開き方

Xcodeで `Components/PlaybackControlDesigns.swift` のPreviewを開く。

- `Verse · All playback designs`：比較ページ。「試す」から字幕文脈付きの個別画面へ。
- `Verse · 01 Focus` 〜 `Verse · 04 Split`：それぞれ同じ字幕文脈、画面下部への配置。
- `Verse · Dark`：4案のDark比較。
- `Verse · Accessibility`：Focusの大きい文字。

比較画像はSwiftUIの `ImageRenderer` で同じ比較ビューを描画したもの。
画像の生成・コンパイル成功はSimulatorでの操作検証とは区別する。
採用時は `PlayerModel` への接続、実際の字幕・動画・リングスライダー、
iPhone/iPad/macOSのリサイズ、VoiceOver、各操作、Reduce Motionを別途検証する。

## 比較画像の再生成

macOS 26以降と、フルXcode 26以降（`xcode-select` または `DEVELOPER_DIR` で選択）が必要。
リポジトリのチェックアウトから実行する。Tuist生成、パッケージ取得、Simulator起動は不要。

```sh
mise render-verse-playback

# 任意の出力先（相対パスはリポジトリルート基準）
mise render-verse-playback "/path/to/design exports"
```

既定の出力先はGit管理外の `.tmp/verse-playback-designs/`。

- `verse-playback-light.png` / `verse-playback-dark.png`：実際の比較Viewから生成。
- `render-info.txt`：描画条件、画像サイズ、macOS / Xcode / Swift / SDK、
  Gitコミット、View・書き出しプログラム・miseタスクのSHA-256を記録。

幅1040pt・2倍解像度、Locale `ja_JP`、Dynamic Type `large`、左から右の配置に固定する。
書き出しプログラムは `.mise/tools/render-verse-playback/RenderVersePlaybackDesigns.swift`。
比較Viewと一緒に `-D DEBUG` でコンパイルし、画像専用にUIを複製しない。
一時実行ファイルは終了時に削除し、再実行時は出力先の上記3ファイルだけを上書きする。
任意の出力先を指定した場合は、必要に応じてGit管理外の場所を選ぶ。

macOS 26.6.2 / Xcode 26.6 / Swift 6.3.3 / arm64で検証。
フォントやOS・SDKの違いによるピクセル差はあり得るため、完全な画像一致の保証ではない。
このコマンドはmacOSで描画するもので、iOS実表示・操作の検証を代替しない。

## 仕様の扱い

出荷される機能や外観は変えないため、`docs/SPECIFICATION.md` の製品仕様は変更しない。
採用して本番へ統合する際に、関連するGit/Notion Specificationを更新する。
