import SwiftUI

/// Makes a poster of one moment of the light and hands it to the share sheet.
struct PosterView: View {

  let moment: PosterMoment

  @AppStorage(PosterStyle.storageKey) private var style = PosterStyle.plate
  @AppStorage("posterHasGrain") private var hasGrain = true

  @Environment(\.dismiss) private var dismiss

  /// The latest finished drawing. The one before it stays until a choice is drawn, which
  /// is too short a wait to show anything in between.
  @State private var preview: CGImage?
  /// The layouts in small. Their grain would be too fine to see.
  @State private var thumbnails: [PosterStyle: CGImage] = [:]

  private var poster: Poster {
    Poster(moment: moment, style: style, hasGrain: hasGrain)
  }

  var body: some View {
    NavigationStack {
      GeometryReader { geometry in
        let isWide = geometry.size.width > geometry.size.height

        let layout = isWide
          ? AnyLayout(HStackLayout(spacing: 32))
          : AnyLayout(VStackLayout(spacing: 24))

        layout {
          PosterPreview(image: preview, description: description)
            .padding(.leading, 24)
            .padding(.trailing, isWide ? 0 : 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

          PosterOptions(style: $style, hasGrain: $hasGrain, thumbnails: thumbnails)
            .frame(maxWidth: isWide ? 320 : .infinity)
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
            item: poster,
            preview: SharePreview(
              "Dusklit",
              image: preview.map { Image(decorative: $0, scale: 1) } ?? Image(systemName: "photo")
            )
          )
          .accessibilityIdentifier("poster.share")
        }
      }
    }
    .presentationSizing(.page)
    .task(id: poster) {
      let poster = poster
      // A failure leaves the poster before it, and a cancellation is followed by the next.
      guard let image = try? await poster.image(scale: 2), !Task.isCancelled else { return }
      preview = image
    }
    .task {
      for style in PosterStyle.allCases {
        thumbnails[style] = try? await Poster(moment: moment, style: style, hasGrain: false)
          .image(scale: 0.5)
      }
    }
  }

  private var description: String {
    [moment.time, moment.dayAndYear, moment.summary].joined(separator: ", ")
  }
}

/// A sheet of paper on which the drawings of a poster replace each other softly.
private struct PosterSheet: View {

  let image: CGImage?

  var body: some View {
    ZStack {
      if let image {
        Image(decorative: image, scale: 1)
          .resizable()
          .interpolation(.high)
          .id(ObjectIdentifier(image))
          .transition(DissolveTransition())
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .compositingGroup()
    // Not in the stack, where a drawing on its way out would fall behind the paper.
    .background(Color(cgColor: PosterCanvas.paper))
    .aspectRatio(PosterCanvas.size, contentMode: .fit)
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

/// The poster as it will be shared.
private struct PosterPreview: View {

  let image: CGImage?
  let description: String

  var body: some View {
    PosterSheet(image: image)
      .accessibilityElement()
      .accessibilityAddTraits(.isImage)
      .accessibilityLabel("Poster")
      .accessibilityValue(description)
  }
}

/// Chooses the layout of the poster and whether it has a grain.
private struct PosterOptions: View {

  @Binding var style: PosterStyle
  @Binding var hasGrain: Bool
  let thumbnails: [PosterStyle: CGImage]

  var body: some View {
    VStack(spacing: 20) {
      PosterStylePicker(style: $style, thumbnails: thumbnails)

      Toggle("Grain", isOn: $hasGrain)
        .font(.body.weight(.medium))
        // The app's accent is white, like the knob.
        .tint(.gray)
        .padding(.horizontal, 24)
        .frame(maxWidth: 480)
        .accessibilityIdentifier("poster.grain")
    }
  }
}

/// A row of all layouts in small, which keeps the chosen one in view.
private struct PosterStylePicker: View {

  @Binding var style: PosterStyle
  let thumbnails: [PosterStyle: CGImage]

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal) {
        HStack(alignment: .top, spacing: 0) {
          ForEach(PosterStyle.allCases) { option in
            PosterStyleButton(
              title: option.title,
              thumbnail: thumbnails[option],
              isChosen: option == style
            ) {
              style = option
            }
            .accessibilityIdentifier("poster.style.\(option.rawValue)")
          }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Layout")
      }
      .contentMargins(.horizontal, 18, for: .scrollContent)
      .defaultScrollAnchor(.center, for: .alignment)
      .scrollIndicators(.hidden)
      // Also when the device turns, which leaves the row narrower at its old offset.
      .onGeometryChange(for: CGFloat.self, of: \.size.width) { _ in
        proxy.scrollTo(style, anchor: .center)
      }
      .onChange(of: style) {
        withAnimation(.snappy) {
          proxy.scrollTo(style, anchor: .center)
        }
      }
    }
    // Larger names would take the place of the poster. Held down, each one shows larger.
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
  }
}

private struct PosterStyleButton: View {

  let title: LocalizedStringResource
  let thumbnail: CGImage?
  let isChosen: Bool
  let onChoose: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: onChoose) {
      VStack(spacing: 4) {
        PosterSheet(image: thumbnail)
          .frame(width: 56)
          .clipShape(.rect(cornerRadius: 4))
          .padding(4)
          .overlay {
            RoundedRectangle(cornerRadius: 8)
              .strokeBorder(.white, lineWidth: 2)
              .opacity(isChosen ? 1 : 0)
          }

        Text(title)
          .font(.footnote.weight(.medium))
          .fixedSize()
          .padding(.horizontal, 2)
      }
      // Narrow enough for the next layout to show at the edge of an iPhone.
      .frame(minWidth: 68)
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
