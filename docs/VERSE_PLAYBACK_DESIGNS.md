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

## 仕様の扱い

出荷される機能や外観は変えないため、`docs/SPECIFICATION.md` の製品仕様は変更しない。
採用して本番へ統合する際に、関連するGit/Notion Specificationを更新する。
