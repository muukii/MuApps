import SwiftUI

private struct AnimatableContentMargins: ViewModifier, Animatable {
  var margin: CGFloat

  var animatableData: CGFloat {
    get { margin }
    set { margin = newValue }
  }

  func body(content: Content) -> some View {
    content
      .contentMargins(.horizontal, margin)
  }
}

/// A horizontal scroll view that can track its identified child views.
///
/// Bind a `ScrollPosition` to observe and control the aligned item, or use
/// the unmanaged initializer when the caller does not need its position.
public struct Carousel<Content: View>: View {

  /// The child views that make up the carousel's items, provided by the view builder.
  private let content: Content

  /// An optional binding to the carousel's scroll position.
  ///
  /// When present, the caller can use `scrollTo(id:)` and `viewID(type:)` on
  /// the bound position to control and observe the identified child views.
  private let scrollPosition: Binding<ScrollPosition>?

  /// A Boolean value that determines whether user-driven horizontal scrolling is allowed.
  private let isScrollEnabled: Bool

  /// The spacing, in points, between adjacent items in the horizontal stack.
  private let spacing: CGFloat

  /// The additional horizontal content margin applied to the scroll content.
  ///
  /// This is added to both leading and trailing sides via `.contentMargins(.horizontal, ...)`
  /// so items can be centered/aligned nicely within the available width.
  private let margin: CGFloat

  /// Creates a carousel with a bound scroll position.
  ///
  /// Use `scrollPosition.scrollTo(id:)` to choose an item and
  /// `scrollPosition.viewID(type:)` to observe the aligned item.
  ///
  /// - Important: Each child view in `content` must have a stable identity set with
  ///   `.id(_:)`. The caller must configure `ScrollPosition` with the same ID type
  ///   as those children. The carousel cannot verify IDs inside `content`.
  ///
  /// - Parameters:
  ///   - scrollPosition: A binding to the position that controls and observes the carousel.
  ///   - isScrollEnabled: A Boolean value that determines whether user scrolling is enabled.
  ///   - spacing: The spacing between adjacent items.
  ///   - margin: Additional horizontal content margin applied to the scroll content.
  ///   - content: A view builder that produces the carousel's items. Each item
  ///     should be tagged with a stable `.id(_:)` value.
  ///
  /// - Discussion:
  ///   - As the user scrolls and alignment settles, `viewID(type:)` reflects the
  ///     currently aligned item's ID when its type matches the configured ID type.
  ///   - If a requested ID does not match any child, no scrolling occurs.
  ///
  /// - Example:
  ///   ```swift
  ///   struct Example: View {
  ///     @State private var position = ScrollPosition(id: "Two")
  ///
  ///     var body: some View {
  ///       Carousel(scrollPosition: $position) {
  ///         Text("One").id("One")
  ///         Text("Two").id("Two")
  ///         Text("Three").id("Three")
  ///       }
  ///     }
  ///   }
  ///   ```
  public init(
    scrollPosition: Binding<ScrollPosition>,
    isScrollEnabled: Bool = true,
    spacing: CGFloat = 16,
    margin: CGFloat = 0,
    @ViewBuilder content: () -> Content
  ) {
    self.scrollPosition = scrollPosition
    self.isScrollEnabled = isScrollEnabled
    self.spacing = spacing
    self.margin = margin
    self.content = content()
  }

  /// Creates an unmanaged carousel without a bound scroll position.
  ///
  /// Use this initializer when you don't need to programmatically control or observe
  /// the visible item. The carousel still supports user scrolling.
  ///
  /// - Parameters:
  ///   - isScrollEnabled: A Boolean value that determines whether user scrolling is enabled.
  ///   - spacing: The spacing between adjacent items.
  ///   - margin: Additional horizontal content margin applied to the scroll content.
  ///   - content: A view builder that produces the carousel's items.
  public init(
    isScrollEnabled: Bool = true,
    spacing: CGFloat = 16,
    margin: CGFloat = 0,
    @ViewBuilder content: () -> Content
  ) {
    self.scrollPosition = nil
    self.isScrollEnabled = isScrollEnabled
    self.spacing = spacing
    self.margin = margin
    self.content = content()
  }

  public var body: some View {
    let view = ScrollView(.horizontal, showsIndicators: false) {
      LazyHStack(spacing: spacing) {
        // Bind item width to the viewport while leaving its vertical layout
        // to the content, including the scene controls.
        content
          .containerRelativeFrame([.horizontal])
      }
      .scrollTargetLayout()
    }
    .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
    .scrollDisabled(!isScrollEnabled)
    .modifier(AnimatableContentMargins(margin: margin))

    if let scrollPosition {
      // Keep programmatic and user scrolling on the caller's single position.
      view
        .scrollPosition(scrollPosition, anchor: .center)
    } else {
      view
    }
  }
}

#if DEBUG
#Preview("Carousel") {

  @Previewable @State var scrollPosition = ScrollPosition(idType: String.self)

  VStack {
    Text(scrollPosition.viewID(type: String.self) ?? "nil")
    HStack {
      Button("One") {
        scrollPosition.scrollTo(id: "One")
      }
      Button("Two") {
        scrollPosition.scrollTo(id: "Two")
      }
      Button("Three") {
        scrollPosition.scrollTo(id: "Three")
      }
      Button("Clear") {
        scrollPosition = .init(idType: String.self)
      }
    }
    Carousel(scrollPosition: $scrollPosition, margin: 40) {
      Text("One")
        .font(.largeTitle)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: 16)
            .fill(Color.red.opacity(0.3))
        )
        .id("One")
      Text("Two")
        .font(.largeTitle)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: 16)
            .fill(Color.blue.opacity(0.3))
        )
        .id("Two")
      Text("Three")
        .font(.largeTitle)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: 16)
            .fill(Color.green.opacity(0.3))
        )
        .id("Three")
    }
    .padding(.horizontal, 20)
  }
}

#Preview("Carousel default") {

  @Previewable @State var scrollPosition = ScrollPosition(id: "Two")

  VStack {
    HStack {
      Button("One") {
        scrollPosition.scrollTo(id: "One")
      }
      Button("Two") {
        scrollPosition.scrollTo(id: "Two")
      }
      Button("Three") {
        scrollPosition.scrollTo(id: "Three")
      }
      Button("Clear") {
        scrollPosition = .init(idType: String.self)
      }
    }
    Carousel(scrollPosition: $scrollPosition) {
      Text("One")
        .font(.largeTitle)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: 16)
            .fill(Color.red.opacity(0.3))
        )
        .id("One")
      Text("Two")
        .font(.largeTitle)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: 16)
            .fill(Color.blue.opacity(0.3))
        )
        .id("Two")
      Text("Three")
        .font(.largeTitle)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: 16)
            .fill(Color.green.opacity(0.3))
        )
        .id("Three")
    }
  }
}

@available(iOS 18, *)
#Preview("Carousel disabled scroll") {

  @Previewable @State var scrollPosition = ScrollPosition(id: "Two")

  VStack {
    Text("User scroll is disabled")
      .font(.caption)
      .foregroundColor(.secondary)
    Text("Use buttons to navigate")
      .font(.caption2)
      .foregroundColor(.secondary)

    HStack {
      Button("One") {
        scrollPosition.scrollTo(id: "One")
      }
      Button("Two") {
        scrollPosition.scrollTo(id: "Two")
      }
      Button("Three") {
        scrollPosition.scrollTo(id: "Three")
      }
      Button("Clear") {
        scrollPosition = .init(idType: String.self)
      }
    }

    Carousel(scrollPosition: $scrollPosition, isScrollEnabled: false) {
      Text("One")
        .font(.largeTitle)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: 16)
            .fill(Color.red.opacity(0.3))
        )
        .id("One")
      Text("Two")
        .font(.largeTitle)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: 16)
            .fill(Color.blue.opacity(0.3))
        )
        .id("Two")
      Text("Three")
        .font(.largeTitle)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: 16)
            .fill(Color.green.opacity(0.3))
        )
        .id("Three")
    }
  }
}

#Preview("Carousel margin adjustment") {

  @Previewable @State var scrollPosition = ScrollPosition(idType: String.self)
  @Previewable @State var margin: CGFloat = 40

  VStack {
    HStack {
      Text("Margin: \(Int(margin))")
        .monospacedDigit()
      Slider(value: $margin, in: 0...120, step: 1)
    }
    .padding(.horizontal)

    HStack {
      Button("One") {
        scrollPosition.scrollTo(id: "One")
      }
      Button("Two") {
        scrollPosition.scrollTo(id: "Two")
      }
      Button("Three") {
        scrollPosition.scrollTo(id: "Three")
      }
    }

    Carousel(scrollPosition: $scrollPosition, margin: margin) {
      Text("One")
        .font(.largeTitle)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: 16)
            .fill(Color.red.opacity(0.3))
        )
        .id("One")
      Text("Two")
        .font(.largeTitle)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: 16)
            .fill(Color.blue.opacity(0.3))
        )
        .id("Two")
      Text("Three")
        .font(.largeTitle)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: 16)
            .fill(Color.green.opacity(0.3))
        )
        .id("Three")
    }
  }
}

#endif
