import SwiftUI

/// Makes a poster of one moment of the light and hands it to the share sheet.
struct PosterView: View {

  let moment: PosterMoment

  /// Not in `AppStorage`, unlike the other choices: the carousel writes it while it scrolls,
  /// and it would come back from there as a new position, which ends the scroll with a jump.
  @State private var style = PosterStyle.saved
  /// Like the faces of a watch, each layout keeps its own.
  @State private var typefaces = Dictionary(
    uniqueKeysWithValues: PosterStyle.allCases.map { ($0, PosterTypeface.saved(for: $0)) })
  @AppStorage(PosterFormat.storageKey) private var format = PosterFormat.story
  @AppStorage("posterHasGrain") private var hasGrain = true

  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL

  @State private var hasInstagram = InstagramStory.isAvailable
  @State private var isOpeningInstagram = false

  /// The latest finished drawing of each layout. The one before it stays until a choice is
  /// drawn, which is too short a wait to show anything in between.
  @State private var prints: [PosterStyle: Print] = [:]

  /// A poster with its drawing.
  private struct Print {
    let poster: Poster
    let image: CGImage
  }

  var body: some View {
    NavigationStack {
      GeometryReader { geometry in
        let isWide = geometry.size.width > geometry.size.height

        let layout = isWide
          ? AnyLayout(HStackLayout(spacing: 0))
          : AnyLayout(VStackLayout(spacing: 20))

        layout {
          PosterCarousel(
            style: $style, format: format, drawings: prints.mapValues(\.image),
            description: description)

          let options = isWide
            ? AnyLayout(HStackLayout(spacing: 0))
            : AnyLayout(VStackLayout(spacing: 16))
          options {
            PosterTypefaces(typeface: typeface, sample: sample, isWide: isWide)
            PosterOptions(format: $format, hasGrain: $hasGrain, isWide: isWide)
          }
          // Three equal columns in both rows, or two columns as wide as their names.
          .frame(maxWidth: 360)
          .fixedSize(horizontal: isWide, vertical: false)
          .padding(.horizontal, isWide ? 24 : 16)
          // Larger names would take the place of the poster. Held down, each one shows larger.
          .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .padding(.top, 8)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .navigationTitle("Poster")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") {
            dismiss()
          }
        }
        if hasInstagram {
          ToolbarItem(placement: .topBarTrailing) {
            Button("Instagram") {
              openInstagram()
            }
            .disabled(!canOpenInstagram)
            .accessibilityHint("Opens the poster as a new story")
            .accessibilityIdentifier("poster.instagram")
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          ShareLink(
            item: poster(style),
            preview: SharePreview(
              "Dusklit",
              image: prints[style].map { Image(decorative: $0.image, scale: 1) }
                ?? Image(systemName: "photo")
            )
          )
          .accessibilityIdentifier("poster.share")
        }
      }
    }
    .presentationSizing(.page)
    .onChange(of: style) {
      style.save()
    }
    .task(id: posters) {
      await draw()
    }
  }

  /// The typeface of the layout in the middle.
  private var typeface: Binding<PosterTypeface> {
    Binding {
      typefaces[style]!
    } set: { typeface in
      typefaces[style] = typeface
      typeface.save(for: style)
    }
  }

  private func poster(_ style: PosterStyle) -> Poster {
    Poster(
      moment: moment, style: style, format: format, typeface: typefaces[style]!,
      hasGrain: hasGrain
    )
  }

  private var posters: [Poster] {
    PosterStyle.allCases.map(poster)
  }

  /// Draws the layouts that have changed, from the chosen one outwards.
  private func draw() async {
    let chosen = PosterStyle.allCases.firstIndex(of: style)!
    func distance(_ index: Int) -> Int { abs(index - chosen) }
    let order = PosterStyle.allCases.indices.sorted { distance($0) < distance($1) }

    // Those in sight change together.
    var inSight: [PosterStyle: Print] = [:]
    for index in order {
      if distance(index) > 1, !inSight.isEmpty {
        prints.merge(inSight) { $1 }
        inSight = [:]
      }
      let poster = poster(PosterStyle.allCases[index])
      guard prints[poster.style]?.poster != poster else { continue }
      // A failure leaves the drawing before it, and a cancellation is followed by the next.
      let image = try? await poster.image(scale: 1.25)
      guard !Task.isCancelled else { return }
      guard let image else { continue }
      if distance(index) <= 1 {
        inSight[poster.style] = Print(poster: poster, image: image)
      } else {
        prints[poster.style] = Print(poster: poster, image: image)
      }
    }
  }

  private var canOpenInstagram: Bool {
    switch format {
    case .story: !isOpeningInstagram
    // Instagram documents no way to open a new post with a picture.
    case .post: false
    }
  }

  private func openInstagram() {
    let poster = poster(style)
    isOpeningInstagram = true
    Task {
      defer { isOpeningInstagram = false }
      guard let jpeg = try? await poster.jpegData() else { return }
      InstagramStory.place(background: jpeg)
      openURL(InstagramStory.url)
    }
  }

  /// The hour of the moment, to show the typefaces with.
  private var sample: String {
    String(moment.time.prefix(2))
  }

  private var description: String {
    [moment.time, moment.dayAndYear, moment.summary].joined(separator: ", ")
  }
}

/// All layouts side by side. The one in the middle is chosen.
private struct PosterCarousel: View {

  @Binding var style: PosterStyle
  let format: PosterFormat
  let drawings: [PosterStyle: CGImage]
  let description: String

  var body: some View {
    GeometryReader { geometry in
      // The same for both formats, so that another one does not move the row. Its
      // neighbors stay in sight on either side.
      let width = min(geometry.size.width * 0.74, geometry.size.height * 0.66)

      ScrollViewReader { proxy in
        ScrollView(.horizontal) {
          LazyHStack(spacing: 20) {
            ForEach(PosterStyle.allCases) { option in
              PosterPage(
                title: option.title,
                description: description,
                drawing: drawings[option],
                format: format,
                isChosen: option == style
              ) {
                withAnimation(.snappy) { style = option }
              }
              .frame(width: width)
              .scrollTransition(.interactive, axis: .horizontal) { page, phase in
                page.scaleEffect(1 - 0.1 * abs(phase.value))
              }
              .accessibilityIdentifier("poster.style.\(option.rawValue)")
            }
          }
          .scrollTargetLayout()
          .accessibilityElement(children: .contain)
          .accessibilityLabel("Layout")
        }
        .safeAreaPadding(.horizontal, (geometry.size.width - width) / 2)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollPosition(id: Binding(get: { style }, set: { style = $0 ?? style }))
        .scrollIndicators(.hidden)
        // Pages of another width leave a different one in the middle, for example after a
        // turn of the phone, while the buttons still change the chosen one.
        .onChange(of: width) {
          proxy.scrollTo(style, anchor: .center)
        }
      }
    }
  }
}

private struct PosterPage: View {

  let title: LocalizedStringResource
  let description: String
  let drawing: CGImage?
  let format: PosterFormat
  let isChosen: Bool
  let onChoose: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: onChoose) {
      VStack(spacing: 12) {
        PosterSheet(image: drawing, format: format)
          .frame(maxHeight: .infinity)

        Text(title)
          .font(.footnote.weight(.medium))
          .foregroundStyle(isChosen ? .primary : .secondary)
      }
      .contentShape(.rect)
    }
    .buttonStyle(LookButtonStyle())
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    .accessibilityShowsLargeContentViewer {
      Text(title)
    }
    .accessibilityLabel(Text(title))
    .accessibilityValue(description)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}

/// A sheet of paper on which the drawings of a poster replace each other softly.
private struct PosterSheet: View {

  let image: CGImage?
  let format: PosterFormat

  var body: some View {
    // The sheet takes its new shape together with the drawing that has it.
    let size = image.map { CGSize(width: $0.width, height: $0.height) } ?? format.size

    Color.clear
      .overlay {
        if let image {
          Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.high)
            // While the sheet changes its shape, drawings are cropped and never stretched.
            .scaledToFill()
            .id(ObjectIdentifier(image))
            .transition(DissolveTransition())
        }
      }
      .compositingGroup()
      // Not with the drawings, where one on its way out would fall behind the paper.
      .background(Color(cgColor: PosterCanvas.paper))
      .clipShape(.rect(cornerRadius: 6))
      .aspectRatio(size, contentMode: .fit)
      .animation(.smooth(duration: 0.3), value: image)
  }
}

/// Fades drawings into each other without letting the paper through.
///
/// Two half faded drawings on top of each other cover only three quarters of what is
/// behind them, and the light paper would flash. Added up, they always cover all of it.
private struct DissolveTransition: Transition {

  func body(content: Content, phase: TransitionPhase) -> some View {
    content
      .opacity(phase.isIdentity ? 1 : 0)
      .blendMode(.plusLighter)
  }
}

/// Chooses the typeface of the layout in the middle.
private struct PosterTypefaces: View {

  @Binding var typeface: PosterTypeface
  let sample: String
  let isWide: Bool

  var body: some View {
    let layout = isWide
      ? AnyLayout(VStackLayout(spacing: 12))
      : AnyLayout(HStackLayout(spacing: 8))

    layout {
      ForEach(PosterTypeface.allCases) { option in
        PosterOptionButton(title: option.title, isChosen: option == typeface) {
          typeface = option
        } icon: {
          Text(sample)
            .font(option.sampleFont)
            .accessibilityHidden(true)
        }
        .accessibilityIdentifier("poster.typeface.\(option.rawValue)")
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Typeface")
  }
}

extension PosterTypeface {

  /// Close to the type of the posters, at the size of a button.
  fileprivate var sampleFont: Font {
    switch self {
    case .expanded: .system(size: 18, weight: .medium).width(.expanded)
    case .compressed: .system(size: 26, weight: .heavy).width(.compressed)
    case .thin: .system(size: 24, weight: .thin)
    }
  }
}

/// Chooses the format of all posters and whether they have a grain.
private struct PosterOptions: View {

  @Binding var format: PosterFormat
  @Binding var hasGrain: Bool
  let isWide: Bool

  var body: some View {
    let layout = isWide
      ? AnyLayout(VStackLayout(spacing: 12))
      : AnyLayout(HStackLayout(spacing: 8))

    layout {
      ForEach(PosterFormat.allCases) { option in
        PosterOptionButton(title: option.title, isChosen: option == format) {
          format = option
        } icon: {
          RoundedRectangle(cornerRadius: 3)
            .strokeBorder(lineWidth: 2)
            .aspectRatio(option.size, contentMode: .fit)
            .frame(height: 24)
        }
        .accessibilityIdentifier("poster.format.\(option.rawValue)")
      }

      PosterOptionButton(title: "Grain", isChosen: hasGrain) {
        hasGrain.toggle()
      } icon: {
        Image(systemName: "aqi.medium")
          .font(.system(size: 22, weight: .medium))
      }
      // Between the buttons, so that it takes no part in the columns.
      .overlay(alignment: isWide ? .top : .leading) {
        Rectangle()
          .fill(.separator)
          .frame(width: isWide ? 44 : 1, height: isWide ? 1 : 44)
          .offset(x: isWide ? 0 : -4, y: isWide ? -6 : 0)
      }
      .accessibilityIdentifier("poster.grain")
    }
  }
}

private struct PosterOptionButton<Icon: View>: View {

  let title: LocalizedStringResource
  let isChosen: Bool
  let onChoose: @MainActor @Sendable () -> Void
  @ViewBuilder let icon: Icon

  var body: some View {
    Button(action: onChoose) {
      VStack(spacing: 4) {
        icon
          .frame(width: 44, height: 44)
          .background(.fill.tertiary, in: .circle)
          .padding(4)
          .overlay {
            Circle()
              .strokeBorder(.white, lineWidth: 2)
              .opacity(isChosen ? 1 : 0)
          }

        Text(title)
          .font(.footnote.weight(.medium))
          .fixedSize()
      }
      .frame(minWidth: 72, maxWidth: .infinity)
      .contentShape(.rect)
    }
    .buttonStyle(LookButtonStyle())
    .animation(.snappy, value: isChosen)
    .accessibilityShowsLargeContentViewer {
      Text(title)
    }
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}

#Preview {
  PosterView(
    moment: PosterMoment(
      date: .now,
      timeZone: .current,
      coordinate: .estimated(for: .current),
      form: .edge,
      pattern: SkyPattern(date: .now),
      motionTime: 0
    )
  )
}
