import SwiftUI

/// Makes a poster of one moment of the light and hands it to the share sheet.
struct PosterView: View {

  let moment: PosterMoment

  /// Not in `AppStorage`, unlike the other choices: the carousel writes it while it scrolls,
  /// and it would come back from there as a new position, which ends the scroll with a jump.
  @State private var style = PosterStyle.saved
  @AppStorage(PosterFormat.storageKey) private var format = PosterFormat.story
  @AppStorage("posterHasGrain") private var hasGrain = true

  @Environment(\.dismiss) private var dismiss

  /// The latest finished drawing of each layout. The one before it stays until a choice is
  /// drawn, which is too short a wait to show anything in between.
  @State private var drawings: [PosterStyle: CGImage] = [:]

  /// What all layouts are drawn again for.
  private struct Print: Equatable {
    let format: PosterFormat
    let hasGrain: Bool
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
            style: $style, format: format, drawings: drawings, description: description)
          PosterOptions(format: $format, hasGrain: $hasGrain, isWide: isWide)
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
        ToolbarItem(placement: .confirmationAction) {
          ShareLink(
            item: poster(style),
            preview: SharePreview(
              "Dusklit",
              image: drawings[style].map { Image(decorative: $0, scale: 1) }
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
    .task(id: Print(format: format, hasGrain: hasGrain)) {
      await draw()
    }
  }

  private func poster(_ style: PosterStyle) -> Poster {
    Poster(moment: moment, style: style, format: format, hasGrain: hasGrain)
  }

  /// Draws all layouts, from the chosen one outwards.
  private func draw() async {
    let chosen = PosterStyle.allCases.firstIndex(of: style)!
    func distance(_ index: Int) -> Int { abs(index - chosen) }
    let order = PosterStyle.allCases.indices.sorted { distance($0) < distance($1) }

    // Those in sight change together.
    var inSight: [PosterStyle: CGImage] = [:]
    for index in order {
      let style = PosterStyle.allCases[index]
      // A failure leaves the drawing before it, and a cancellation is followed by the next.
      let image = try? await poster(style).image(scale: 1.25)
      guard !Task.isCancelled else { return }
      if distance(index) <= 1 {
        inSight[style] = image
      } else {
        drawings.merge(inSight) { $1 }
        inSight = [:]
        drawings[style] = image ?? drawings[style]
      }
    }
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

/// Chooses the format of the poster and whether it has a grain.
private struct PosterOptions: View {

  @Binding var format: PosterFormat
  @Binding var hasGrain: Bool
  let isWide: Bool

  var body: some View {
    let layout = isWide
      ? AnyLayout(VStackLayout(spacing: 12))
      : AnyLayout(HStackLayout(spacing: 12))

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

      Divider()
        .frame(width: isWide ? 44 : nil, height: isWide ? nil : 44)
        .padding(isWide ? .vertical : .horizontal, 4)

      PosterOptionButton(title: "Grain", isChosen: hasGrain) {
        hasGrain.toggle()
      } icon: {
        Image(systemName: "aqi.medium")
          .font(.system(size: 22, weight: .medium))
      }
      .accessibilityIdentifier("poster.grain")
    }
    .padding(.horizontal, 24)
    // Larger names would take the place of the poster. Held down, each one shows larger.
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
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
      .frame(minWidth: 60)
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
