# Timer — design sheet

## One Thing / scope

残り時間をひと目で読み、円の中央でタイマーを開始・一時停止する。
参考画像を縦方向へ組み替える、単一タイマーのiPhone/iPadアプリ。
仮定：画面名はTimer、初期値は20分。配布設定、複数タイマー、履歴、Live Activityは対象外。

## Layers / constraints

- 上からTimerと状態、残り時間、青い円形コントロール、Stop。時間設定は待機・完了時の時間表示から標準sheetへ。実行中の時間変更は行わない。
- 参考画像由来：黒地、白文字、青い面、シアンの進捗、暗いStop。Light/Darkとも同じ黒い計器盤（アプリでDarkを明示）。色だけで状態を伝えず、Ready / Running / Paused / Finishedも表示。
- 選定値：横余白24、間隔8 / 16 / 24 / 32 / 48、最大幅400、円形面の角丸64、Stopの角丸24。画面の高さが不足する場合は標準ScrollViewで縦スクロール。文字と操作はsafe area内。
- 文字は3役：残り時間96pt light（largeTitleに追従、等幅数字）、操作22pt medium（title2）、状態17pt regular（body）。アクセシビリティサイズでは折り返し・縦スクロールを許す。時間だけは一行維持のため縮小可能。
- 色は`TimerStyle`が所有。背景#050505、文字#FFFFFF、副文字#B4B8BC、面#184E68、トラック#10384D、accent#00D9EF、Stop#2C2C2E。円は同心：面の幅に対し外周inset40/320、線幅24/320、中心の黒い円は同じ中心から線幅の内側に配置。角丸矩形を二重に重ねない。
- タップ領域は44pt以上。円の中央だけでなく青い面全体がButton。時間設定も表示全体がButton。VoiceOverは残り時間と各アクションを読み上げる（毎秒の強制アナウンスなし）。
- Motion：状態変更は`.smooth`、押下は`.snappy`。Reduce Motionでは装飾的な状態アニメーションを省略。進捗は時刻から直接描画し、アニメーション待ちで入力をロックしない。

## State sketch

```text
Ready ── Start ──> Running ── Pause ──> Paused
  ↑                  ↑                  │
  │                  └──── Resume ─────┘
  └────── Stop ───────┴─────────────────┘
                     │ deadline
                     ↓
                  Finished ── Start ──> Running (full duration)
```

時間設定：Ready/Finished → sheet（独立した下書き）→ SetでReady。Cancel/スワイプ閉じは変更なし。
開始・停止・再開の連打はその時点の状態へ同期的に適用。アニメーション完了を待たない。
sheetのドラッグと反転はシステムに任せ、独自ドラッグは導入しない。
Signature：シアンの同心リングが残り時間そのものを示し、中央の再生/停止記号だけが状態を切り替える。

## Behavior / verification boundary

- 1秒〜23時間59分59秒を設定。期限時刻ベースでバックグラウンド復帰と再起動時も残り時間を復元。一時停止中は進まない。Stopは設定時間に戻す。
- 完了時はFinishedと0:00を表示。通知を許可するとバックグラウンドでも標準のローカル通知（音付き）を予約する。許可しなくてもタイマーは動くが背景通知はない。OSの通知設定や集中モードを上書きするアラームではない。
- カタログ：本番コンポーネントを使うReady / Running / Paused / Finished / large textの`#Preview`。実時間・通知に依存しない固定値。
- レビュー証跡はPRに記録。未実施のUI操作、四つの割り込みテスト、VoiceOver、実機通知、起動性能をpass扱いにしない。
