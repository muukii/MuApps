#if DEBUG
  import SwiftUI

  struct PlaybackControlDesigns: View {

    @State private var selectedDesign: PlaybackDesign?

    var body: some View {
      ScrollView {
        PlaybackDesignComparison(onOpen: { selectedDesign = $0 })
      }
      .background(.background)
      .sheet(item: $selectedDesign) { design in
        PlaybackDesignStage(design: design)
      }
    }
  }

  enum PlaybackDesign: String, CaseIterable, Identifiable {
    case focus, rail, studio, split

    var id: Self { self }

    var number: String {
      switch self {
      case .focus: "01"
      case .rail: "02"
      case .studio: "03"
      case .split: "04"
      }
    }

    var title: String { rawValue.capitalized }

    var subtitle: String {
      switch self {
      case .focus: "再生を中心に、ひとつの面へ。"
      case .rail: "薄く、軽く。字幕の領域を広く。"
      case .studio: "時間と区間を、操作の主役に。"
      case .split: "目的ごとに分け、余白でつなぐ。"
      }
    }
  }

  struct PlaybackDesignComparison: View {

    private let onOpen: (@MainActor @Sendable (PlaybackDesign) -> Void)?

    init(onOpen: (@MainActor @Sendable (PlaybackDesign) -> Void)? = nil) {
      self.onOpen = onOpen
    }

    var body: some View {
      VStack(alignment: .leading, spacing: 32) {
        VStack(alignment: .leading, spacing: 12) {
          Text("VERSE  /  PLAYBACK STUDIES")
            .font(.caption.monospaced().weight(.semibold))
            .tracking(2)
            .foregroundStyle(.secondary)

          Text("同じ操作、4つのかたち。")
            .font(.largeTitle.weight(.bold))

          Text("02:16 / 08:42  ·  1×  ·  再生中  ·  ループ OFF")
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
        }

        ViewThatFits(in: .horizontal) {
          cards(columns: 2).frame(minWidth: 760)
          cards(columns: 1)
        }

        Text("DESIGN EXPLORATION  ·  同一のローカル状態を使用。本番のプレイヤーは変更していません。")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      .padding(24)
      .frame(maxWidth: 1040)
      .frame(maxWidth: .infinity)
    }

    private func cards(columns: Int) -> some View {
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 24), count: columns),
        spacing: 24
      ) {
        ForEach(PlaybackDesign.allCases) { design in
          VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
              Text(design.number)
                .font(.caption.monospaced().weight(.semibold))
                .foregroundStyle(.secondary)

              Text(design.title)
                .font(.title2.weight(.semibold))

              Spacer(minLength: 0)

              if let onOpen {
                Button("試す", systemImage: "arrow.up.right") { onOpen(design) }
                  .font(.subheadline)
                  .frame(minHeight: 44)
                  .accessibilityLabel("\(design.title)を試す")
              }
            }

            Text(design.subtitle)
              .font(.subheadline)
              .foregroundStyle(.secondary)

            PlaybackDesignPanel(design: design)
              .frame(maxWidth: .infinity, alignment: .top)
          }
          .padding(.horizontal, 4)
          .padding(.vertical, 16)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
      }
    }
  }

  private struct PlaybackDesignStage: View {

    private let design: PlaybackDesign

    @Environment(\.dismiss) private var dismiss

    init(design: PlaybackDesign) {
      self.design = design
    }

    var body: some View {
      NavigationStack {
        ScrollView {
          VStack(alignment: .leading, spacing: 28) {
            Text("The art of paying attention")
              .font(.title2.weight(.semibold))

            Text("LOCAL UI PROTOTYPE · メディア再生なし")
              .font(.caption.monospaced())
              .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 24) {
              cue("02:03", "We often think of attention as something we pay.", active: false)
              cue("02:16", "But attention is also something we can practice.", active: true)
              cue("02:38", "A little more slowly. One moment at a time.", active: false)
            }
          }
          .padding(24)
        }
        .safeAreaInset(edge: .bottom) {
          ScrollView {
            PlaybackDesignPanel(design: design)
              .padding(16)
              .frame(maxWidth: 540)
              .frame(maxWidth: .infinity)
          }
          .fixedSize(horizontal: false, vertical: true)
        }
        .navigationTitle(design.title)
        #if os(iOS)
          .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("閉じる", systemImage: "xmark") { dismiss() }
          }
        }
      }
    }

    private func cue(_ time: String, _ text: String, active: Bool) -> some View {
      VStack(alignment: .leading, spacing: 8) {
        Text(time)
          .font(.caption.monospacedDigit())
          .foregroundStyle(.secondary)

        Text(text)
          .font(.title3.weight(active ? .semibold : .regular))
          .foregroundStyle(active ? .primary : .secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(active ? 20 : 0)
      .background(.primary.opacity(active ? 0.04 : 0), in: .rect(cornerRadius: 20))
    }
  }

  struct PlaybackDesignFixture {
    static let duration: Double = 522
    static let cueTimes: [Double] = [
      0, 26, 52, 78, 101, 123, 136, 158, 184, 210, 236, 262, 288, 314, 340, 366, 392, 418, 444, 470,
      496,
    ]

    var time: Double = 136
    var isPlaying = true
    var rate: Double = 1
    var isLooping = false
    var isStepMode = false
    var repeatStart: Double?
    var repeatEnd: Double?

    mutating func seek(to time: Double) {
      self.time = min(Self.duration, max(0, time))
    }

    mutating func seek(by seconds: Double) {
      seek(to: time + seconds)
    }

    mutating func jumpCue(forward: Bool) {
      if forward {
        seek(to: Self.cueTimes.first(where: { $0 > time }) ?? Self.duration)
      } else {
        seek(to: Self.cueTimes.last(where: { $0 < time }) ?? 0)
      }
    }

    mutating func setRepeatStart() {
      repeatStart = min(time, Self.duration - 0.25)
      if let repeatEnd, repeatEnd <= (repeatStart ?? 0) { self.repeatEnd = nil }
    }

    mutating func setRepeatEnd() {
      guard let repeatStart, time > repeatStart else { return }
      repeatEnd = time
    }

    mutating func adjustRepeatStart(by delta: Double) {
      guard let repeatStart else { return }
      self.repeatStart = max(0, min((repeatEnd ?? Self.duration) - 0.25, repeatStart + delta))
    }

    mutating func adjustRepeatEnd(by delta: Double) {
      guard let repeatStart, let repeatEnd else { return }
      self.repeatEnd = min(Self.duration, max(repeatStart + 0.25, repeatEnd + delta))
    }
  }

  private struct PlaybackDesignPanel: View {

    private let design: PlaybackDesign
    private let panelShape = RoundedRectangle(cornerRadius: 32)

    @State private var playback: PlaybackDesignFixture
    @State private var isEditingRepeat: Bool
    @State private var isSelectingRate = false
    @State private var outerBackward: SeekMode = .cue
    @State private var innerBackward: SeekMode = .seconds(3)
    @State private var innerForward: SeekMode = .seconds(3)
    @State private var outerForward: SeekMode = .cue

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var surfaceInset: CGFloat {
      switch design {
      case .rail, .studio: 4
      case .focus, .split: 8
      }
    }

    private var contentInset: CGFloat {
      design == .studio ? 20 : 16
    }

    private var utilityCornerRadius: CGFloat {
      max(0, panelShape.cornerSize.width - surfaceInset - contentInset)
    }

    init(
      design: PlaybackDesign,
      playback: PlaybackDesignFixture = .init(),
      isEditingRepeat: Bool = false
    ) {
      self.design = design
      self._playback = .init(initialValue: playback)
      self._isEditingRepeat = .init(initialValue: isEditingRepeat)
    }

    var body: some View {
      VStack(spacing: 16) {
        switch design {
        case .focus:
          VStack(spacing: 12) {
            timeline
            transport
            Divider().padding(.vertical, 4)
            utilities
          }
          .padding(contentInset)
          .background(.background, in: .rect(corners: .concentric))
          .padding(surfaceInset)
          .background(.primary.opacity(0.07), in: panelShape)
          .overlay { panelShape.strokeBorder(.primary.opacity(0.06)) }
          .containerShape(panelShape)
          .shadow(color: .black.opacity(0.06), radius: 20, y: 8)

        case .rail:
          VStack(spacing: 12) {
            timeline
            transport
            utilities
          }
          .padding(.horizontal, 8)

        case .studio:
          VStack(spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
              Text(Self.timeString(playback.time))
                .font(.largeTitle.monospacedDigit().weight(.light))
              Text("/ " + Self.timeString(PlaybackDesignFixture.duration))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
              Spacer(minLength: 0)
              Image(systemName: playback.isStepMode ? "pause.rectangle" : "captions.bubble")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
            scrubber
            transport
            utilities
              .padding(.top, 10)
              .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.12)).frame(height: 1) }
          }
          .padding(contentInset)
          .background(Color(white: 0.14), in: .rect(corners: .concentric))
          .padding(surfaceInset)
          .background(Color(white: 0.06), in: panelShape)
          .containerShape(panelShape)
          .environment(\.colorScheme, .dark)

        case .split:
          VStack(spacing: 16) {
            timeline.padding(.horizontal, 12)
            transport
            utilities
          }
        }

        if isEditingRepeat {
          repeatEditor
        }
      }
      .buttonStyle(.plain)
      .animation(reduceMotion ? nil : .snappy, value: isEditingRepeat)
      .accessibilityIdentifier("playback-design-\(design.rawValue)")
    }

    private var timeline: some View {
      VStack(spacing: 0) {
        HStack {
          Text(Self.timeString(playback.time))
            .foregroundStyle(.primary)
          Spacer(minLength: 0)
          Text(Self.timeString(PlaybackDesignFixture.duration))
            .foregroundStyle(.secondary)
        }
        .font(.caption.monospacedDigit().weight(.medium))
        .accessibilityHidden(true)

        scrubber
      }
    }

    private var scrubber: some View {
      GeometryReader { geometry in
        let width = geometry.size.width
        let progress = playback.time / PlaybackDesignFixture.duration

        ZStack(alignment: .leading) {
          Capsule().fill(.primary.opacity(0.12))
          Capsule().fill(.red).frame(width: max(0, width * progress))

          if let start = playback.repeatStart, let end = playback.repeatEnd {
            Capsule()
              .fill(.orange.opacity(0.6))
              .frame(width: width * (end - start) / PlaybackDesignFixture.duration, height: 8)
              .offset(x: width * start / PlaybackDesignFixture.duration)
          }

          Circle()
            .fill(.red)
            .frame(width: 10, height: 10)
            .offset(x: max(0, min(width - 10, width * progress - 5)))
        }
        .frame(height: 4)
        .frame(height: 44)
        .contentShape(.rect)
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              guard width > 0 else { return }
              playback.seek(to: value.location.x / width * PlaybackDesignFixture.duration)
            }
        )
      }
      .frame(height: 44)
      .accessibilityElement()
      .accessibilityLabel("再生位置")
      .accessibilityValue(
        "\(Self.timeString(playback.time)) / \(Self.timeString(PlaybackDesignFixture.duration))"
      )
      .accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: playback.seek(by: 3)
        case .decrement: playback.seek(by: -3)
        @unknown default: break
        }
      }
    }

    @ViewBuilder
    private var transport: some View {
      if dynamicTypeSize.isAccessibilitySize {
        transportFrame(stackedTransport, shape: panelShape)
      } else {
        ViewThatFits(in: .horizontal) {
          transportFrame(horizontalTransport, shape: .capsule)
          transportFrame(stackedTransport, shape: panelShape)
        }
      }
    }

    private var horizontalTransport: some View {
      HStack(spacing: design == .rail ? 0 : 4) {
        seekButton(forward: false, mode: $outerBackward)
        seekButton(forward: false, mode: $innerBackward)
        Spacer(minLength: 0)
        playButton
        Spacer(minLength: 0)
        seekButton(forward: true, mode: $innerForward)
        seekButton(forward: true, mode: $outerForward)
      }
    }

    @ViewBuilder
    private func transportFrame(
      _ content: some View,
      shape: some RoundedRectangularShape
    ) -> some View {
      if design == .rail || design == .split {
        content
          .padding(8)
          .background(.background, in: .rect(corners: .concentric))
          .padding(surfaceInset)
          .background(.primary.opacity(0.065), in: shape)
          .overlay { shape.strokeBorder(.primary.opacity(0.06)) }
          .containerShape(shape)
          .shadow(color: .black.opacity(design == .split ? 0.05 : 0), radius: 12, y: 5)
      } else {
        content
      }
    }

    private var stackedTransport: some View {
      VStack(spacing: 12) {
        playButton
        HStack(spacing: 8) {
          seekButton(forward: false, mode: $outerBackward)
          seekButton(forward: false, mode: $innerBackward)
          Spacer(minLength: 0)
          seekButton(forward: true, mode: $innerForward)
          seekButton(forward: true, mode: $outerForward)
        }
      }
    }

    private var playButton: some View {
      Button {
        playback.isPlaying.toggle()
      } label: {
        Image(systemName: playback.isPlaying ? "pause" : "play")
          .symbolVariant(playback.isStepMode ? .none : .fill)
          .font(.title2.weight(.semibold))
          .foregroundStyle(design == .rail && colorScheme == .dark ? .black : .white)
          .frame(width: design == .focus ? 68 : 56, height: design == .focus ? 68 : 56)
          .background(design == .rail ? Color.primary : Color.red, in: .circle)
      }
      .accessibilityLabel(playback.isPlaying ? "一時停止" : "再生")
      .accessibilityValue(playback.isStepMode ? "ステップモード" : "通常モード")
      .contextMenu {
        Toggle("Step Mode", isOn: $playback.isStepMode)
      }
    }

    private func seekButton(forward: Bool, mode: Binding<SeekMode>) -> some View {
      Button {
        switch mode.wrappedValue {
        case .cue:
          playback.jumpCue(forward: forward)
        case .currentCue:
          playback.seek(
            to: PlaybackDesignFixture.cueTimes.last(where: { $0 <= playback.time }) ?? 0)
        case .seconds(let seconds):
          playback.seek(by: Double(seconds) * (forward ? 1 : -1))
        }
      } label: {
        Group {
          switch mode.wrappedValue {
          case .cue, .currentCue:
            Image(systemName: forward ? "forward.end" : "backward.end")
          case .seconds(let seconds):
            Image(systemName: forward ? "goforward" : "gobackward")
              .overlay {
                Text("\(seconds)")
                  .font(.system(size: 9, weight: .semibold))
                  .offset(y: 1)
              }
          }
        }
        .font(.title3.weight(.medium))
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(.rect)
      }
      .accessibilityLabel(mode.wrappedValue.label(forward: forward))
      .contextMenu {
        Button("字幕単位") { mode.wrappedValue = .cue }
        if !forward {
          Button("現在の字幕の先頭") { mode.wrappedValue = .currentCue }
        }
        ForEach([3, 5, 10, 15, 30], id: \.self) { seconds in
          Button("\(seconds)秒") { mode.wrappedValue = .seconds(seconds) }
        }
      }
    }

    private var utilities: some View {
      let layout =
        dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(spacing: 8))
        : AnyLayout(HStackLayout(spacing: 8))

      return layout {
        Button {
          isSelectingRate = true
        } label: {
          utilityLabel(
            "\(playback.rate.formatted())×", symbol: "speedometer", active: playback.rate != 1)
        }
        .confirmationDialog("再生速度", isPresented: $isSelectingRate, titleVisibility: .visible) {
          ForEach([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { rate in
            Button("\(playback.rate == rate ? "✓ " : "")\(rate.formatted())×") {
              playback.rate = rate
            }
          }
        }
        .accessibilityLabel("再生速度、\(playback.rate.formatted())倍")

        Button {
          playback.isLooping.toggle()
        } label: {
          utilityLabel("Loop", symbol: "repeat", active: playback.isLooping)
        }
        .accessibilityLabel("ループ")
        .accessibilityValue(playback.isLooping ? "オン" : "オフ")

        Button {
          isEditingRepeat.toggle()
        } label: {
          utilityLabel(
            "A—B", symbol: "point.forward.to.point.capsulepath",
            active: isEditingRepeat || playback.repeatEnd != nil)
        }
        .accessibilityLabel("A–Bリピート設定")
        .accessibilityValue(isEditingRepeat ? "編集中" : "閉じています")
      }
      .font(.subheadline.weight(.medium))
    }

    private func utilityLabel(_ title: String, symbol: String, active: Bool) -> some View {
      Label(title, systemImage: symbol)
        .font(.caption.weight(.semibold))
        .foregroundStyle(active ? Color.red : Color.primary.opacity(0.7))
        .frame(maxWidth: .infinity, minHeight: 44)
        .background {
          if design == .split || active {
            if design == .focus || design == .studio {
              ConcentricRectangle(corners: .concentric(minimum: .fixed(utilityCornerRadius)))
                .fill(Color.red.opacity(0.1))
            } else {
              Capsule().fill(active ? Color.red.opacity(0.1) : Color.primary.opacity(0.055))
            }
          }
        }
        .contentShape(.rect)
    }

    private var repeatEditor: some View {
      let shape = RoundedRectangle(cornerRadius: 24)

      return VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text("A–Bリピート").font(.headline)
          Spacer(minLength: 0)
          Button("完了", systemImage: "checkmark") { isEditingRepeat = false }
            .frame(minWidth: 44, minHeight: 44)
        }

        repeatPoint(
          "A", time: playback.repeatStart, set: { playback.setRepeatStart() },
          adjust: { playback.adjustRepeatStart(by: $0) })
        repeatPoint(
          "B",
          time: playback.repeatEnd,
          canSet: playback.repeatStart.map { playback.time > $0 } ?? false,
          set: { playback.setRepeatEnd() },
          adjust: { playback.adjustRepeatEnd(by: $0) }
        )

        Button("区間をクリア") {
          playback.repeatStart = nil
          playback.repeatEnd = nil
        }
        .frame(minHeight: 44)

        Text("現在位置をA・Bに設定。BはAより後に設定します。")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      .padding(16)
      .background(.background, in: .rect(corners: .concentric))
      .padding(4)
      .background(.primary.opacity(0.065), in: shape)
      .containerShape(shape)
      .transition(.opacity)
    }

    private func repeatPoint(
      _ title: String,
      time: Double?,
      canSet: Bool = true,
      set: @escaping @MainActor @Sendable () -> Void,
      adjust: @escaping @MainActor @Sendable (Double) -> Void
    ) -> some View {
      HStack {
        Button(action: set) {
          Text(
            "\(title)  \(time.map { String(format: "%02d:%05.2f", Int($0) / 60, $0.truncatingRemainder(dividingBy: 60)) } ?? "--:--")"
          )
          .font(.subheadline.monospacedDigit())
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .disabled(!canSet)
        .accessibilityLabel("\(title)を現在位置に設定")

        Button {
          adjust(-0.25)
        } label: {
          Image(systemName: "minus").frame(minWidth: 44, minHeight: 44)
        }
        .disabled(time == nil)
        .accessibilityLabel("\(title)を0.25秒前へ")

        Button {
          adjust(0.25)
        } label: {
          Image(systemName: "plus").frame(minWidth: 44, minHeight: 44)
        }
        .disabled(time == nil)
        .accessibilityLabel("\(title)を0.25秒後へ")
      }
    }

    private static func timeString(_ time: Double) -> String {
      let seconds = Int(time)
      return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private enum SeekMode {
      case cue, currentCue
      case seconds(Int)

      func label(forward: Bool) -> String {
        switch self {
        case .cue: forward ? "次の字幕" : "前の字幕"
        case .currentCue: "現在の字幕の先頭"
        case .seconds(let seconds): "\(seconds)秒\(forward ? "先へ" : "戻る")"
        }
      }
    }
  }

  #Preview("Verse · All playback designs", traits: .fixedLayout(width: 1040, height: 1040)) {
    PlaybackControlDesigns()
  }

  #Preview("Verse · 01 Focus") {
    PlaybackDesignStage(design: .focus)
  }

  #Preview("Verse · 02 Rail") {
    PlaybackDesignStage(design: .rail)
  }

  #Preview("Verse · 03 Studio") {
    PlaybackDesignStage(design: .studio)
  }

  #Preview("Verse · 04 Split") {
    PlaybackDesignStage(design: .split)
  }

  #Preview("Verse · Dark", traits: .fixedLayout(width: 1040, height: 1040)) {
    PlaybackControlDesigns()
      .preferredColorScheme(.dark)
  }

  #Preview("Verse · Accessibility") {
    PlaybackControlDesigns()
      .environment(\.dynamicTypeSize, .accessibility3)
  }

  #Preview("Verse · A–B") {
    PlaybackDesignPanel(
      design: .focus,
      playback: .init(rate: 1.25, isLooping: true, repeatStart: 123, repeatEnd: 158),
      isEditingRepeat: true
    )
    .padding(16)
  }
#endif
