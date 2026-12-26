# Thoughts (AmbientLight App)

## Concept

- 端末の画面を単なる照明の代用品ではなく、空間に置く「光の作品」として扱う。
- 画面全体を均一に色で埋めるのではなく、黒い余白の中に、柔らかいが知覚できる境界を持つ光のオブジェクトを置く。
- 抽象的なエフェクト名ではなく、薄明、地平線、残光、空や宇宙の現象など、光が生まれる情景を一つの Scene として編集する。
- Scene の動きは主役にしない。静止、または呼吸に近い非常に遅い変化によって、長く置いておける光にする。
- 鑑賞中は操作 UI を完全に隠し、光と黒い余白だけを残す。

## Direction: Sun and Moon (2026-12-27)

- ユーザーの指示で方向転換した。緯度経度と時刻に合わせた太陽と月の光だけを表示し、既存の4 Sceneと調整UIは削除した。
- 光は黒い空間に浮かぶ物体として扱い、ベゼルには必ず黒で到達する。画面の縁に沿う形のマスクは輪郭を見せてしまうため、光そのものを縁の手前で消す。
- 位置、色、月の満ち欠けと傾きは実際の空に従う。大きさだけは作品としての誇張で、実寸では点になる。
- SwiftUIの `dithersColor` はリニア空間でノイズを足し、黒を最大14/255持ち上げるため使わない。
- 参考: [2D Sun（周縁減光とコロナの減衰、CC0）](https://godotshaders.com/shader/2d-sun-with-bloom-filter-coronal-flares/)、[SunCalc（月の輝く縁の向き）](https://github.com/mourner/suncalc)、[Air mass（Kasten–Youngの式）](https://en.wikipedia.org/wiki/Air_mass_(solar_energy))、[Limb darkening](https://en.wikipedia.org/wiki/Limb_darkening)。コードは移植していない。

## 以前の構想: Light Painting Scenes（2026-12-27 に終了）

- 2026-09-06: ユーザーの指示で先頭の `Solar Field` を削除した。当時は Amber Fog、Aurora、Color Tide、Firelight、Moon Smoke の5種類で、初期表示は Amber Fog とした。
- 2026-09-23: ユーザーの指示で末尾の Firelight と Moon Smoke を削除した。現在は Amber Fog、Aurora、Color Tide の3種類で、旧ID 5・6の保存値は Amber Fog に戻す。以下の Light Painting の構想は後続候補として扱う。
- Amber Fog は、1900 K を基準とするローソクの暖かな照明として調整する。色温度から算出した色に、光量・暖かさ・広がりが連動する不規則で小さな揺らぎを重ねる。色温度、揺らぎ、明るさを個別に調整でき、揺らぎをゼロにすると静かな光になる。
- 2026-10-09: ユーザーの指示で、実際のローソクの輝度変化により忠実な Candle を Amber Fog の次に追加した。静かな空気ではほぼ一定で、空気が動いたときだけ約 10 Hz の揺らぎ、急な沈み込み、わずかに行き過ぎる回復が起きる。Amber Fog は従来の連続的な揺らぎとして残す。
- 2026-10-09: 実機計測で、シェーダーの出力だけでは SwiftUI が EDR を有効にせず SDR 白で頭打ちになっていたことが分かった。全 Scene で headroom タグ付きの色をシェーダー引数に渡して EDR を有効にした。あわせてアプリ内に画面輝度スライダーを追加した。
- Scene ごとに独自の色、形、光の重なり、境界の柔らかさを持たせる。
- HDR peakは任意倍率ではなく、その時点でdisplayが利用できるEDR headroomへ自動追従する。ただし要求するheadroomはSDR白の4倍に固定し、画面輝度に比例して光の明るさが変わるようにする（2026-10-09）。必要であれば境界の柔らかさと動きの量を後から調整可能にする。
- 現在の長押しによる Scene switcher と、操作後に UI が消える表示体験は維持する。
- Light Dockから15分・30分・1時間を選べるsleep timerを用意し、終了時は光を消して端末の自動sleepを再び許可する。
- 後続候補として、Scene 固有の ambient sound、外部ディスプレイ／プロジェクター出力を検討する。

## Product Boundary

- iPhone の画面だけでは、壁や天井へ大きな光を投影する物理照明の体験は再現できない。アプリ単体では、自己発光する画面上の `light painting` として成立させる。
- 室内全体へ広げる体験は、AirPlay、外部ディスプレイ、または実際のプロジェクターを使う別の出力経路が必要になる。
- 参考製品の名称、固有のグラデーション、構図、サウンドを直接複製せず、自然現象を光の Scene に変換する考え方だけを取り入れる。

## References

- [Halo Edition](https://www.haloedition.com/)
- [Halo One](https://www.haloedition.com/products/halo-one)
- [Halo Horizon](https://www.haloedition.com/products/horizon)
- [Soundscapes](https://www.haloedition.com/pages/soundscapes)
- [About Halo Edition](https://www.haloedition.com/pages/about)
