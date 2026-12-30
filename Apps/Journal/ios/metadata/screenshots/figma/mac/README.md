# Tinycurve Mac App Store screenshots

日本語5枚・英語5枚。Figmaの1280×800フレームから2倍の2560×1600 JPEGを書き出した素材です。

最新版は **v2（ウインドウ85%版）** です。全10枚のウインドウを初版から15%縮小し、右側の配置枠の中央に揃えました。ウインドウは約641.54×571.2 pt、上端は114.4 ptです。文言・文字サイズ・配色・撮影素材は保持しています。

## Figma

- [日本語のMac用フレーム](https://www.figma.com/design/5Z1M9P1SPXQwb3NE1m4ixy/Tinycurve.app?node-id=739-43)
- [English Mac frames](https://www.figma.com/design/5Z1M9P1SPXQwb3NE1m4ixy/Tinycurve.app?node-id=739-139)

見出し・本文・ブランド名・配置・ウインドウ装飾は編集可能です。アプリ画面は独立した画像レイヤーです。既存のiPhone・iPad素材とPage 1は、配置前後の構造・文言・寸法・画像・書き出し設定の比較で変更なしを確認しています。

## ファイル

- `ja/`、`en/`: 各5枚の完成JPEG。Figmaの書き出しバイトをそのまま保存。
- `preview-ja.jpg`、`preview-en.jpg`: 確認用の一覧。提出画像は各言語フォルダ内のJPEG。
- `native/`: 加工前のMacウインドウPNG 8枚。
- `figma-verification.json`: フレームID、画像ハッシュ、文字の配置、既存素材の比較結果。
- `validation.json`: 完成JPEGの寸法・形式・SHA-256とネイティブ素材のSHA-256。
- `Tinycurve-Mac-AppStore-2026-10-01-v2.zip`: 最新版の納品用ZIP。
- `Tinycurve-Mac-AppStore-2026-10-01.zip`: 比較用に残した初版ZIP。

## 撮影元と編集範囲

`/Applications/Tinycurve.app` の **4.0.0 (1)** を、専用の **Tinycurve Demo** Vaultで撮影しました。内容は架空の日記、Todo、Bauhaus作品です。日記とTodoは日本語・英語の実画面をそれぞれ撮影し、言語を含まない作品・共有メニュー・編集画面は両言語で再利用しています。アプリのシステムUIは英語のままです。

| 番号 | 内容 | ネイティブ素材 |
| --- | --- | --- |
| 01 | 瞬間を残す / Moments | `01-bauhaus-ja.png` |
| 02 | 振り返る / Reflect | `02-reflect-ja.png`、`02-reflect-en.png` |
| 03 | 大切な人と / Together | `03-together-ja.png` + `03-sharing-popover.png` |
| 04 | これからのこと / What's next | `04-todo-ja.png`、`04-todo-en.png` |
| 05 | 思い出になる / Memories | `05-editor-ja.png` |

撮影には許可済みのmacOS `screencapture` を使用。メインウインドウは1514×1348 px、共有ポップオーバーは648×294 pxです。画像は縦横比を保って配置しています。

### Figmaで加えた装飾

撮影中、macOSのリモート操作インジケーターが左上のウインドウボタン部分に表示されます。完成画像では、そのOS表示だけを背景色と3つの編集可能なウインドウボタンで覆っています。レイヤー名は `Window decoration · covers OS remote-control indicator`。加工前PNGには元の表示を保持しています。角丸と影もFigmaの効果です。

03の共有ポップオーバーは、別に撮影した実際のOSウインドウを、メインウインドウ内の元の位置（433,39 pt）へ重ねています。日記本文やアプリの操作部品は描き直していません。

## 撮影後の状態

- 位置情報の自動添付は撮影時だけオフにし、終了後にオンへ復帰したことを確認。
- 最初のデモ日記には位置情報が自動添付されましたが、地図を含むキャプチャは納品画像・Figma素材に使用していません。
- 共有UIの表示によりDemo Vaultに非公開の共有レコードが準備された可能性があります。宛先の選択・招待・メッセージ送信は行っていません。
- 最後の返信下書きを消してReplyを解除し、Tinycurve DemoのBauhaus絞り込み画面に戻しました。

## 検証と利用範囲

10枚すべてのJPEGについて、保存後に2560×1600、RGB、アルファなし、SHA-256を確認。全画像の一覧と、長い見出し・共有メニューの拡大表示を確認しています。日本語5枚目と英語の長い見出しは、元の文言を保って改行を調整しました。

App Storeの寸法参考: [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

撮影済みのインストール版と今後提出する配布ビルドとの一致は未確認です。アプリコード・製品仕様・App Store Connectへの変更、リリース用ビルド、アップロードはこの作業に含みません。
