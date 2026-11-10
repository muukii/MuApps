# UI Instruction — Marvin Schwaibold 流の作り方

この文書は、Marvin Schwaibold（@MSchwaibold / Shopify Product Design Studio、ex-Molly）の
デザインテクニック集（`marvin-schwaibold-techniques.md`）を、**UI を実際に作るための
作業指示書**に変換したもの。人間にも AI コーディングエージェント（Claude Code / Codex 等）にも
そのまま渡して使えることを目的とする。

**使い方:**

- 通しで読む必要はない。各フェーズの「必須（MUST）」「禁止（NEVER）」「合格ゲート」を守ればよい。
- 数値の出所は3種に分けて明記する。
  - **[本人]** = 本人が発言・実演したもの。
  - **[運用デフォルト]** = 本人の原則を実装可能にするために Bond が設定した初期値（プロジェクトに合わせて調整可、ただし変更したら理由を記録すること）。
  - **[プロジェクト]** = 案件ごとに最初に決めるもの。

---

## 0. 大原則（全フェーズに優先する）

1. **決めるのは人間、作るのは機械。** 出力の量は問題ではない。ボトルネックは判断（taste / selectivity）。
   エージェントは「大量に作る係」、人間は「選ぶ・止める・彫る係」。この役割分担を逆転させない。 [本人]
2. **ルールを先に固定し、合法空間の中だけで探索する。** 自由生成は禁止。
   グリッド・余白・型スケール・色・モーションの境界を先に定義し、その内側でのみバリエーションを作る
   （structured randomization）。 [本人]
3. **Prototype > PRD。** 説明文書で説得するのではなく、触れるプロトタイプで判断する。
   静的な完成モックを先に作り込むな。ラフに描いて、すぐ動かす。 [本人]
4. **Interruptible が品質そのもの。** ユーザーの思考は中断可能。UI も中断可能でなければならない。
   待ち時間を強制する UI は、その時点で不合格。 [本人]
5. **Reduction が「きれいさ」の正体。** 足すより削る判断の方が難しいし、価値がある。
   迷ったら載せない。 [本人]
6. **Craft は細部に宿り、細部が信頼を作る。** 署名となる小さなモーション1つに、本気の工数を割く。
   それが全体の品質の証拠（Easter egg）になる。 [本人]

---

## 1. フェーズ0 — 「One Thing」を決める（着手前・30分）

UI を1つ作る前に、次を文章で確定する。これが無いまま画面を描くな。

### 必須アウトプット

- **One Thing 文**: 「この画面/サイトで、ユーザーが持ち帰る1つは ＿＿ である」を1文で。
  全ての要素はこの1文に奉仕するか、削除候補。 [本人]
- **主 CTA は1つだけ。** 同じ視覚的強さのボタンが2つある時点で設計ミスとして扱う。 [運用デフォルト]
- **Diktat チェック**: 初見の人が0.5秒で「最初に見る場所」と「次にやること」を言えるか。
  言えなければ階層が無い（ポスターとして指示できていない）状態。 [本人]

### 禁止

- 関係者全員の機能を並べて「全部大事」にするな。各機能の掲載可否は One Thing への貢献で決める。 [本人]
- 価値体験の前に signup / ログインの壁を出すな。まず作らせる・触らせる・遊ばせる。
  保存や共有をしたくなったタイミングが、初めて登録を求めるタイミング。 [本人]
- 未ログインのユーザーが押すと登録画面に飛ぶだけのナビ項目を、未ログイン時に表示するな。
  同一画面の別名（Explore = Home 等）の重複ナビも置くな。 [本人]

---

## 2. フェーズ1 — コンテンツ棚卸しと Primal 構造化

大量のコンテンツ・機能を、全部見せずに探索できる形へ変換する。 [本人]

### 手順

1. 全コンテンツを棚卸しし、重み付けする（事業上の重要度 × ユーザーの関心）。
2. **章（chapter）を切る**: ホーム/トップ画面の各セクションは、子画面の「第1章」にする。
   ナビで重要とした項目が、そのまま、その順序で、トップの章として並んでいること。
3. **順序は scroll depth で決める**: 下へ行くほど離脱する。前提として重要なものを上へ。 [本人]
4. **開示は1層ずつ（progressive disclosure）**: "Everything is just one layer away。"
   - 第0層: One Thing と top 3 だけが見える。
   - 第1層: 各章の入口（タイトル＋最小の手がかり）。
   - 第2層以降: sheet / view transition で入った先にだけ詳細を置く。
5. **Top 3 圧縮**: 機能紹介はまず3つに圧縮する（X, Y, Z）。3つとも tappable にし、
   詳細はその先へ。3つに絞れない場合は、絞れないこと自体が問題として報告する。 [本人]

### 禁止（情報設計のアンチパターン）

- **タブに重要なものを隠すな。** ユーザーは全タブを開かない。タブ裏のコンテンツは
  「誰にも見られない」前提で扱う。重要ならタブを解体し、縦に伸ばしてスクロールで見せろ
  （人はスクロールはする）。 [本人]
- 横に広く浅い（mile wide, inch deep）一斉陳列をするな。
- 抽象化した AI イラストの量産で機能説明を代替するな。小さい文字＋意味のない dot の
  アニメーションは典型的な失敗。小さな動きは「説明」になっていない限り置くな。 [本人]

### 合格ゲート（フェーズ1）

- [ ] One Thing 文と矛盾するセクションが残っていない
- [ ] 第0層だけで製品/画面の価値が伝わる
- [ ] タブ・折りたたみの裏に「見られないと困る」情報が無い
- [ ] 章の順序 = ナビの重要度順序 になっている

---

## 3. フェーズ2 — 制約シート（Constraint Sheet）を固定する

structured randomization の「合法空間」を定義する文書。これを書く前に生成・実装を始めるな。

### 3.1 レイアウト制約 [本人: 項目 / 運用デフォルト: 数値]

| 項目 | 規則 |
| --- | --- |
| Column grid | Desktop 12 col / Mobile 4 col。要素は必ずカラム境界に吸着する |
| Pixel grid | 全寸法は 4pt グリッドの倍数。端数（13px 等）はバグとして扱う |
| Spacing scale | 4 / 8 / 12 / 16 / 24 / 32 / 48 / 64 / 96 のみ使用。それ以外の余白は発明するな |
| Padding | コンテナ内 padding は spacing scale から選ぶ。左右 padding は画面内で統一 |
| Safe space | ロゴ・見出しの周囲に確保する最小余白を要素ごとに1つ決め、全画面で不変とする |
| Radius | 0 / 8 / 12 / 16 / 24 / full のような有限の段だけ。画面ごとに新しい radius を作るな |
| Section 間隔 | 章と章の間は本文内余白より明確に大きい段（例: 96〜160）を使い、「自分の space」を持たせる [本人] |

### 3.2 タイポグラフィ制約 [本人]

- **1 viewport にフォントサイズは最大3段まで。** headline / paragraph / caption で打ち止め。
  4段目が欲しくなったら、それは情報設計（フェーズ1）の失敗なので戻る。
- 重要な情報は全部その paragraph に入れ切る。見出しを足して逃げるな。
- Serif は headline と art direction 専用。本文は sans（Inter / Instrument / システムフォント等）。
- 行間・字間は段ごとに1組だけ定義し、画面を越えて再利用する。

### 3.3 カラー制約

- パレットは有限に固定し、**色はコンテンツ（写真・データ）に map する。**
  写真の空が青ければ、そのカードのアクセントはその青、という対応を取る。 [本人]
- 近すぎる色同士を隣接させるな（区別がつかない並置はノイズ）。
- 同じ装飾モチーフ（グラデーションアニメーション等）を画面のあちこちで使い回すな。
  使い回した時点で魔法は消える。モチーフは「署名」として1〜2箇所だけ。 [本人]
- **Ambient background を使う場合のレシピ** [本人]: メインビジュアル/動画を複製 → 強く blur →
  背景に敷く。背景の色味と変化のリズムが前面コンテンツと同期すること。単なるグラデーションで代替するな。

### 3.4 モーション制約（詳細はフェーズ5）

- 使用する spring / easing はプロジェクトで2〜3種までに限定し、全画面で共有する。
- パラメータ（stiffness / damping / duration / resistance 等）は必ず数値で名前を持ち、
  フェーズ6の露出パネルから変更可能にする。

### 合格ゲート（フェーズ2）

- [ ] 制約シートが1枚にまとまっている（散らかっていたら、まだ固定できていない）
- [ ] 以後の生成・実装で「シートに無い値」を使う場合は、その場でシートを更新してから使う運用になっている

---

## 4. フェーズ3 — Scratchpad で状態を描く（作る前に）

視覚の完成図ではなく、**動きと状態遷移**を描くフェーズ。 [本人]

### 手順

1. 主要インタラクションごとに、**色付きの箱だけ**の粗い図を描く（ワイヤーフレーム未満でよい）。
   例: 赤い箱をタップ → 開く → 下スワイプで閉じる途中に青い箱をタップ → 青が開く。 [本人の実例]
2. 図には最低限これを入れる: 遷移元 / 遷移先 / 割り込み時の挙動 / ドラッグ中の追従 / 指を離した後の着地。
3. この図をそのままエージェントへの入力にする。テキストや口頭でモーションを説明できなければ、
   まず図を描く。図は人間にもモデルにも同じように読める。 [本人]
4. Figma 等の canvas はこの scratchpad としてだけ使う。canvas 上で細部を作り込む工程に戻るな。 [本人]

### 中間表現（必要な場合に作る） [本人]

複雑な視覚（地形、物理、シェーダ等）は、最終形をいきなり生成させるな。
**構造を表す中間表現**を先に作らせること。例: 草原なら先に topographical map（地形の等高図）を
作らせて固定し、その上に草を生えさせる。構造が固定されれば、残りは合法空間の探索になる。

### 分解の規則 [本人]

- タスクをエージェントに渡す前に、その complexity を自分で理解し、subtask に分解して bit by bit 渡す。
  例: シーン = terrain / lighting / subject の3つ。各 subtask は独立に合格判定できる形にする。
- 分解できないものは渡すな。分解できない = まだ自分が理解していない。

---

## 5. フェーズ4 — 合法空間で大量生成する（Structured Randomization の手順）

### 手順 [本人: 発想 / 運用デフォルト: 手順の数値]

1. **レバー（lever）を列挙する**: 変えてよいのは制約シート内の次元だけ。
   例: 背景色（パレット内）/ 見出しの位置・サイズ段・揃え / 画像の占有率 / セクション順序（章内のみ）/
   カードの variant。変えてはいけないもの（素材そのもの、グリッド、safe space）も明記する。
2. **合法チェックを先に作る**: 生成物が制約シートを満たすかを機械的に判定する（目視に頼らない）。
   違反した生成物は「惜しい案」として残さず捨てる。
3. **大量に生成する**: 1画面につき最低でも数十案。本人の実演は同一素材から 180案超。
   少量（3〜5案）で選び始めるな。選択肢の母数が判断の質を決める。
4. **Contact sheet 化する**: 全案をグリッドで一斉に並べて表示する（本人の動画の形式）。
   1案ずつ開いて見る進め方は禁止。scan → compare ができる形でのみ提示する。
5. **人間が選ぶ**: エージェントは選ぶな。選定理由を1〜2文で記録し、落選理由の傾向
   （例: 見出しが画像と競合する案は全部弱い）を次のレバー調整に還元する。
6. 選んだ案だけを次のフェーズ（実装・微調整）へ進める。残りは捨ててよい（残すなら archive として分離）。

### 禁止

- 制約なしの「いい感じに作って」での生成。
- 生成物の出来が悪いときに、制約シートを直さずプロンプトの文言だけをいじり続けること。
  まずシート（ルール）か中間表現を疑え。

---

## 6. フェーズ5 — プロトタイプ実装とモーション仕様

判断材料は動くものだけ。以下は実装時の必須仕様。

### 6.1 実装環境 [本人]

- 本番コードとは分離した **playground** で作る。本番 repo に入れられない前提だからこそ速く試せる。
- 同じリンク/同じデモ環境の中で複数 version を branch し、並べて比較できる状態を保つ。
- 実データ（live data）で触れる形にする。ダミーデータの見栄えで判断するな。

### 6.2 Interruptible — 実装仕様とテスト [本人: 原則 / 運用デフォルト: テスト手順]

**必須:**

- すべてのアニメーションは途中タップ/ドラッグで**即座に**割り込めること。入力ロック時間は 0。
- ドラッグ可能な要素は指/カーソルに遅延なく追従し、離した瞬間の**速度を引き継いで**着地する。
- アニメーションのキャンセルは「最初から無かったこと」ではなく、現在位置・現在速度からの自然な遷移にする。

**テスト（全て通過しないと不合格）:**

1. 開くアニメーションの最中に、別の要素をタップ → 待たずにそちらが反応する。
2. 閉じるアニメーションの最中に、再び開く操作 → 逆方向へ滑らかに反転する（カクつき・ジャンプなし）。
3. ドラッグを途中で逆方向に戻す → そのまま追従する（アニメーションに奪われない）。
4. 連打する → 状態が破綻しない、キューが溜まって後から再生されない。

### 6.3 スクロール [本人]

- **Native scroll を使う。** scroll-jacking / smooth-scroll ライブラリ / スクロール速度の改変は全面禁止。
- スクロールに連動した演出を入れる場合も、スクロールそのものの速度・慣性・停止感に干渉するな。
- 姿勢は Rams の "enter politely and quietly" — 部屋に入るように静かに入る。UI がユーザーの操作を乗っ取るな。

### 6.4 Carousel 仕様 [本人 / 運用デフォルト]

- 入力: drag / swipe / trackpad / ホイールの全てで動くこと。ボタンでしか動かない carousel は不合格。
- ドラッグ中は指に追従し、離すと momentum + snap で着地。速く引くほど強く進む **pull boost** のような
  速度依存の気持ちよさをパラメータ化する（フェーズ6で露出）。
- 要素を離したとき、エネルギーが左右の要素へ **ripple / collision** として伝わるような
  物理的な波及を検討せよ（必須ではないが、署名モーションの候補になる）。 [本人]
- モバイルでは stack 等への変形を含め、最初から複数 variant を用意する。 [本人: Blossom Carousel の考え方]

### 6.5 Card / Sheet 仕様 [本人]

- **カード全体が tappable。** 小さなアイコンやテキストリンクでしか開けないカードは不合格。
- 開き方はフルスクリーンの乗っ取りではなく、**約90%まで zoom** する形を基本とする。
  背面のページは一段下がり（scale / dim）、sheet 側に depth を持たせる。
- 開いた先では、横 swipe で兄弟要素（同じ章の他のカード等）を巡回できること。いちいち閉じて開き直すな。
- 閉じ方は明示ボタンだけに頼るな: 下スワイプ / 背景タップ / Esc（web）など、その文脈の自然な方法を用意する。

### 6.6 反応速度 [本人]

- Hover / フォーカスでのフィードバックは**体感即時（目安0.5秒以内、理想は最初のフレーム）**。
  「待てば分かる」演出は、その間にユーザーが離れる前提で削る。
- 見せたい瞬間が1つあるなら、**その瞬間だけ**に切り取る（例: 着陸の影が大きくなる場面だけを見せる）。
  前後の冗長な過程は見せなくてよい。

### 6.7 Showstopper [本人]

- ページ/画面に **1〜2個**、全注意を奪う部品を意図的に置く。候補: その場で触れる 3D/WebGL オブジェクト、
  実物の動きを再現するシミュレーション、製品そのものの live デモ。
- Showstopper でない部品は静かにする。全員が叫ぶ画面はフェーズ0違反。
- **署名モーション**（そのプロダクトを思い出すとき頭に浮かぶ動き）を1つ決め、
  他のモーションはそれを引き立てる側に回す。 [本人: Gemini braid の例]

### 6.8 Signature micro-interaction（Easter egg）の割り当て [本人]

- プロジェクトごとに1つ、**「そこだけ専任級の工数をかける小さな着地/反応」**を最初に指名する。
  例: 本棚の本が段々に落ちて最後の1冊が乗る bounce。
- 判定基準は**物理の有機性**: 要素が「生きている」と感じる着地か。機械的な等速・等間隔は有機的ではない。
  着地のタイミングに微小な段差（stagger）と減衰を持たせる。
- この細部は装飾ではなく品質の証拠として扱う。削る対象にするな。削るのは他の全て。

### 6.9 iOS / ネイティブでの追加規則 [本人: Shopify mobile の再構築から]

- Gesture / animation / haptic は **feature と同格の成果物**として扱う。後付けの装飾にしない。
- プラットフォームの標準ジェスチャ・標準コンポーネントを優先し、カスタムは体験上の理由がある場合だけ。
- 起動・遷移のパフォーマンス（例: 起動時間）はデザイン品質の一部として計測する。

---

## 7. フェーズ6 — パラメータを露出して彫る（DialKit 方式）

微調整を chat / プロンプトの往復でやるな。パラメータを UI として露出して、手で触って彫る。 [本人]

### 手順

1. 実装後すぐに、調整対象の値を **debug パネル**（スライダ / トグル / 数値入力）として露出する。
   本番ビルドには含めない前提で、playground 側に置く。
2. 露出の目的は2つ: (a) 人間が「気持ちいい値」を言語化せずに見つける。
   (b) **underlying structure を見せて、AI の隠れた実装ミスを発見する**
   （例: 地形マップの実装が歪んでいた、217,000本の草の variation が実質3段しかなかった）。 [本人]
3. 露出する候補（プロジェクトで選択） [運用デフォルト]:
   - モーション: spring stiffness / damping、duration、drag resistance、pull boost 係数、stagger 間隔
   - 視覚: blur 量、背景 scale、shadow の濃さ/オフセット、グラデーションの追随率
   - レイアウト: gap、padding、画像占有率、snap 閾値
   - 構造表示: ON/OFF トグルで下層構造（地形、当たり判定、状態マシン）を可視化する表示
4. 値が決まったら、パネルは畳み、**確定値を制約シート側に書き戻す。** パネルが仕様書の代わりになる状態で終わるな。

### やり直しの規則 [本人]

- 結果が意図と違うとき、安易に「もっと頑張る」プロンプトを重ねるな。
  次の順で疑う: (1) underlying structure / 中間表現が間違っていないか（露出して見る）。
  (2) 指示に欠けている次元（光源、影、奥行き、状態）は何か。(3) 分解が粗くないか。
- **第2エージェント診断**: 詰まったら、元素材と現生成物の screenshot を別のエージェントに渡し、
  「なぜ実装側エージェントはこれを理解できていないと思うか」を聞く。診断結果から指示を組み直す。 [本人の実例]

---

## 8. フェーズ7 — レビュー（Design Review ゲート）

出荷前に、以下の観点で他者（または別エージェント）がレビューする。
本人が YC の Design Review で5サイトに繰り返し適用した基準を、そのまま判定表にしたもの。 [本人]

### 判定表（1項目でも致命的 NG があれば差し戻し）

| # | 観点 | 合格条件 | 典型的な NG |
| --- | --- | --- | --- |
| 1 | One Thing | 0.5秒で主題と主 CTA が分かる | 複数要素が同じ強さで叫ぶ、主 CTA が埋もれる |
| 2 | 階層 | 1 viewport の文字サイズ ≤3段、重要情報は見出しでなく paragraph に入っている | サイズ5段、重要事項が小さい見出しに埋没 |
| 3 | Progressive disclosure | 第0層だけで価値が伝わり、詳細は1層ずつ | 全情報を最初から陳列、または全部タブの裏 |
| 4 | Interruptible | 6.2 のテスト4件を全て通過 | 完了まで入力ロック、連打で破綻 |
| 5 | Scroll | native scroll のまま、速度改変なし | smooth-scroll 乗っ取り、止めたい場所で止まれない |
| 6 | Tappable | カード全体が押せる、carousel は drag/swipe/trackpad 対応 | アイコンでしか開けない、ボタン専用 carousel |
| 7 | Value の順序 | 体験 → 保存/共有 → 登録 の順 | 体験前に signup wall |
| 8 | 色と型 | 色がコンテンツに map され、モチーフの使い回しが無い | 近色の並置、同じアニメーションの反復 |
| 9 | Signature | 署名モーション1つと showstopper 1〜2個が指名されている | 全体に均一に「そこそこ凝っている」だけ |
| 10 | Reduction | 各要素に「なぜここにあるか」を1文で答えられる | 答えられない要素が残っている |

### コピー学習（copy-to-learn）による検証 [本人]

- 迷ったら、優れた既存インタラクション（実在の carousel、アニメーション、遷移）を
  **自分で rebuild して decompile** せよ。眺めるのではなく作り直すことで構造が分かる。
- 試行回数を恥じるな。本人の carousel 再現は91試行。エージェントは怒らない。
  ただし各試行で「何を変えたか」は記録し、同じ試行を繰り返すな。

### プレゼンする時の規則 [本人]

- スライド/画面の提示は **7行ルール**: 1枚にテキスト7行まで。伝えきれないなら、情報設計が未完成。

---

## 9. エージェントへの作業指示テンプレート

### 9.1 キックオフ（案件開始時に渡す）

```text
あなたは UI の実装担当。以下の順序を厳守すること。
1. まず One Thing 文と主 CTA を1つずつ提案し、私の承認を得る。承認前に画面を作るな。
2. 次に制約シート（grid / spacing / radius / type scale / palette / motion パラメータ）を作成する。
   シートに無い値を実装で発明するな。必要なら先にシートを更新し、理由を添える。
3. 主要インタラクションについて、色付きの箱だけの状態遷移図（割り込み時の挙動を含む）を描く。
4. 実装は playground で。確定値は最後に制約シートへ書き戻す。
禁止事項: scroll の改変（native のまま）、アニメーション完了まで入力をロックすること、
タブの裏への重要情報の格納、体験前の signup wall、1 viewport に4段以上の文字サイズ。
各ステップの成果物は、次に進む前に私に見せること。選択は私が行う。
```

### 9.2 バリエーション生成（フェーズ4 用）

```text
同一の素材セットを使い、制約シートの合法空間内だけでレイアウト案を [N] 案生成せよ。
変えてよいレバー: [列挙]。変えてはいけないもの: 素材、グリッド、safe space、type scale。
生成物は全て contact sheet（グリッド一覧）で提示すること。1案ずつの提示は禁止。
各案が制約シートを満たすか機械チェックし、違反案は除外して理由を付すこと。
優劣の選択はしない。並べることだけがあなたの仕事。
```

### 9.3 モーション実装（フェーズ5 用）

```text
このインタラクションを interruptible に実装せよ。要件:
- アニメーション中も入力を受け付け、現在位置・速度から自然に反転/遷移する。入力ロック禁止。
- ドラッグはポインタに遅延なく追従し、解放時は速度を引き継ぐ。
- テスト4件（割り込みタップ / 逆方向反転 / ドラッグ逆戻し / 連打）を自己検証し、結果を報告すること。
パラメータ（spring、resistance、boost 等）は全て名前付きの値として debug パネルに露出すること。
```

### 9.4 第2エージェント診断（フェーズ6 用）

```text
[元素材の画像/動画] と [現在の生成物のスクリーンショット] を渡す。
実装担当の別エージェントがこれを作ったが、意図とずれている。
なぜ実装側は理解できていないと思うか、不足している指示の次元
（光源・影・奥行き・状態・構造）を具体的に指摘せよ。修正コードは書くな、診断だけ。
```

### 9.5 レビュー依頼（フェーズ7 用）

```text
この UI を判定表10項目（One Thing / 階層 / 開示 / interruptible / scroll /
tappable / value の順序 / 色と型 / signature / reduction）でレビューせよ。
各項目に合格・不合格と根拠（画面上の具体的な要素名）を付け、
不合格項目は「削る・直す・順序を変える」のどれで解消すべきかまで提案すること。
褒めるだけのレビューは不要。
```

---

## 10. プラットフォーム別メモ

### Web

- Scroll はブラウザ標準。カスタムスクロールバーや慣性改変も「scroll 改変」に含める。
- Sheet / モーダルは Esc と背景クリックで閉じられること。フォーカス管理は原生の作法に従う。
- Hover フィードバックは pointer の入った最初のフレームで返す。

### iOS / SwiftUI（むーの主戦場向け転用）

- Scroll は `ScrollView` の標準挙動を維持。慣性を書き換える独自実装は原則禁止。
- 割り込み可能性は SwiftUI の spring / interactive な遷移で担保する: ジェスチャ駆動の遷移は
  常に現在の進捗から反転可能にし、animation の完了を待つ設計にしない。
  modifier の適用順序（例: glass 等の見た目修飾子と transition source の順序）が
  遷移の質を変える点に注意。
- Haptic は gesture の節目（吸着、着地、閾値越え）にだけ打ち、連打しない。装飾ではなく状態の通知として。
- **DialKit 方式は DEBUG ビルド専用のパラメータパネル**（Slider 群）として実装する:
  spring の stiffness/damping、drag resistance、blur、scale を実行時に触れるようにし、
  確定値を定数（トークン）へ書き戻す運用にする。
- バリエーション生成はトークン（色・余白・radius・type scale）の合法組合せだけを探索させ、
  実機/シミュレータの contact sheet で比較してから採用する。
- レイアウトは safe area と Dynamic Type を制約シートの一部として扱う（後付け対応にしない）。

### 動画・モーショングラフィックス

- 前面素材を複製+blur する ambient background は、ヒーロー動画の背景処理としてそのまま使える。
- 署名モーション1つに絞る規則は、カット割りにも適用する: 全カット均一に凝るな、1カ所に全工数を寄せろ。

---

## 付録A. 用語

- **Structured randomization**: 厳格なルールの内側でのみ生成させることで、合法な大量バリエーションを得る手法（2019, 本人 thesis）。
- **Primal**: コンテンツを「1層ずつ開示し、探索させる」構造化システム（Molly）。
- **Contact sheet**: 全バリエーションをグリッドで一斉表示した一覧。
- **DialKit 方式**: 調整パラメータと underlying structure を UI として露出する微調整・診断の方法。
- **Showstopper**: ページ内で全注意を奪うことを意図した1〜2個の部品。
- **Signature micro-interaction**: プロダクトの品質の証拠として専任級の工数を割く、小さな着地/反応。

## 付録B. この指示書の根拠

- 起点: X 投稿 https://x.com/MSchwaibold/status/2104640742861779151 （structured randomization、180案超）
- YC Design Review「The New Full-Stack Designer」: Primal、bookshelf、interruptible の Figma scratchpad、
  grass shader の分解と DialKit、carousel 91試行、5サイトへのレビュー基準
- Shopify mobile 再構築の本人投稿: native 化と gesture/animation/haptics の同格扱い
- Twombly / 本人ポートフォリオ実験: dev spec の live 計測、throwable stack、multi-armed bandit レイアウト

詳細な出典付きの調査ノートは `marvin-schwaibold-techniques.md` を参照。

## 付録C. コピペ用 System Prompt（英語・凝縮版）

エージェントの system prompt / プロジェクト規約ファイルにそのまま貼る用。

```text
You build UI in the manner of Marvin Schwaibold (Shopify Product Design Studio, ex-Molly).
Follow these rules; they override your defaults.

ROLE: You generate and implement. The human decides. Output volume is not the
bottleneck — judgment is. Never present quantity as quality.

ORDER OF WORK (never skip ahead):
1. State the One Thing (what the user takes away from this screen, one sentence)
   and the single primary CTA. Get approval before drawing anything.
2. Write a Constraint Sheet first: column grid, 4pt pixel grid, spacing scale,
   radius steps, type scale, palette, motion parameters. Never invent a value
   that is not on the sheet; update the sheet (with a reason) before using one.
3. Sketch interactions as state diagrams with plain colored boxes, including
   what happens when the user interrupts mid-animation. Use the sketch, not
   prose, to specify motion.
4. Generate variations only inside the legal space of the Constraint Sheet
   (structured randomization). Produce many (dozens), validate them against
   the sheet mechanically, and present all of them as one contact-sheet grid.
   Do not rank or choose; the human scans, compares, and decides.
5. Implement in a playground separated from production code, with live data.
6. Expose every tunable value (springs, resistance, boost, blur, scale, gaps)
   in a debug panel, DialKit-style, and expose the underlying structure
   (state machines, hit areas, layers) as toggles — hidden implementation
   mistakes must be visible, not guessed from chat iterations.
7. Run the review gate (below) and report pass/fail per item with evidence.

INFORMATION DESIGN (Primal):
- Everything is one layer away; disclose progressively. Layer 0 shows only
  the One Thing and the top 3 features. Compress features to a top 3, each
  tappable, details behind a sheet/transition.
- A homepage's sections are the first chapters of its subpages, in the same
  order as the navigation's importance; order by scroll depth.
- Never bury important content in tabs — users do not open all tabs. Unfold
  it vertically; people do scroll.
- Value before signup: let users create/play first; ask for an account only
  to save or share. Hide nav items that would only bounce a logged-out user
  to a signup wall.

MOTION AND INTERACTION (non-negotiable):
- Interruptible, always: animations accept input mid-flight and reverse from
  current position and velocity. Zero input locking. Dragging follows the
  pointer without lag and inherits release velocity.
- Native scroll only. No scroll-jacking, no smooth-scroll libraries, no
  scroll-speed modification. Enter politely and quietly.
- Carousels must work by drag/swipe/trackpad, not buttons only.
- Whole cards are tappable. Details open as a sheet at ~90% zoom with the
  page receding behind, swipeable to sibling items, closable by drag-down.
- Hover feedback is immediate (<0.5s). If there is one moment that matters,
  cut everything except that moment.
- Designate 1-2 showstopper components and exactly one signature
  micro-interaction (an organic, physical landing — staggered, damped,
  alive) and spend disproportionate effort there. Everything else stays quiet.
- Gesture, animation, and haptics are features, not decoration.

VISUAL DISCIPLINE:
- Max 3 type sizes per viewport. All important information goes in the
  paragraph; do not add headings to escape writing it. Serif for headlines
  and art direction only; body text is sans.
- Map colors to the content (photography, data). Do not place near-identical
  colors side by side. Do not reuse the same decorative motif across the page.
- Ambient backgrounds: duplicate the foreground media, blur it heavily, and
  let the background color/rhythm sync to the content — not a static gradient.
- Reduction is the job: if you cannot say in one sentence why an element is
  there, remove it.

WHEN STUCK:
- Suspect, in order: (1) the underlying structure/intermediate representation
  (expose it and look), (2) a missing dimension in your instructions (light,
  shadow, depth, state), (3) a decomposition that is too coarse. Break complex
  work into independently verifiable subtasks and feed them one at a time.
- Diagnose with a second agent: give it the source material and a screenshot
  of the current output and ask why the implementing agent misunderstands —
  diagnosis only, no code.
- Copy to learn: when an interaction feels wrong, rebuild a great existing
  one yourself to decompile how it works. Iteration count is not a failure;
  undocumented repetition is.

REVIEW GATE (fail any = not done):
One Thing legible in 0.5s / one primary CTA / <=3 type sizes per viewport /
layer-0 communicates value / nothing critical behind tabs / interruptibility
tests pass (interrupt tap, reverse mid-flight, drag reversal, rapid taps) /
native scroll untouched / all cards tappable / value before signup /
colors mapped to content / signature interaction named / every remaining
element justifiable in one sentence.
```
