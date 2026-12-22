#if os(iOS)
import SwiftUI
import UIKit

/// Pages through exactly the supplied items. The host provides aspect-fitted
/// content, a valid selected ID, and any navigation or presentation controls.
public struct PhotoCarousel<Item: Identifiable, Content: View>: View {

  private let items: [Item]
  @Binding private var selection: Item.ID
  private let content: (Item) -> Content

  public init(
    items: [Item],
    selection: Binding<Item.ID>,
    @ViewBuilder content: @escaping (Item) -> Content
  ) {
    self.items = items
    _selection = selection
    self.content = content
  }

  public var body: some View {
    GeometryReader { viewport in
      ScrollView(.horizontal) {
        LazyHStack(spacing: 16) {
          ForEach(items) { item in
            CarouselPage(
              size: viewport.size,
              selected: item.id == selection,
              content: {
                content(item)
              }
            )
            .containerRelativeFrame([.horizontal, .vertical])
            .id(item.id)
          }
        }
        .scrollTargetLayout()
      }
      .scrollIndicators(.hidden)
      .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
      .scrollPosition(
        id: Binding(
          get: {
            selection
          },
          set: {
            if let id = $0 {
              selection = id
            }
          }
        ),
        anchor: .center
      )
    }
  }
}

private struct CarouselPage<Content: View>: UIViewControllerRepresentable {

  let size: CGSize
  let selected: Bool

  @ViewBuilder let content: Content

  func makeUIViewController(context: Context) -> ZoomController<Content> {
    ZoomController()
  }

  func updateUIViewController(
    _ controller: ZoomController<Content>,
    context: Context
  ) {

    controller.update(
      content,
      size: size,
      selected: selected
    )
  }
}

private struct FittedContent<Content: View>: View {
  let content: Content
  let viewport: CGSize
  let measured: (CGSize) -> Void

  var body: some View {
    content
      .onGeometryChange(
        for: CGSize.self,
        of: \.size,
        action: measured
      )
      .frame(width: viewport.width, height: viewport.height)
  }
}

private final class ZoomController<Content: View>: UIViewController, UIScrollViewDelegate {

  private let scroll = UIScrollView()
  private let canvas = UIView()
  private let host = UIHostingController<FittedContent<Content>?>(rootView: nil)
  private var viewport = CGSize.zero
  private var locked = false

  override func loadView() {
    view = scroll
    scroll.contentInsetAdjustmentBehavior = .never
    scroll.showsHorizontalScrollIndicator = false
    scroll.showsVerticalScrollIndicator = false
    scroll.maximumZoomScale = 5
    scroll.decelerationRate = .fast
    scroll.delegate = self
    // At fit, one-finger drags belong to the SwiftUI pager.
    scroll.panGestureRecognizer.minimumNumberOfTouches = 2
    scroll.addSubview(canvas)
    canvas.clipsToBounds = true

    addChild(host)
    host.safeAreaRegions = []
    host.view.backgroundColor = .clear
    canvas.addSubview(host.view)
    host.didMove(toParent: self)

    let tap = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
    tap.numberOfTapsRequired = 2
    scroll.addGestureRecognizer(tap)
  }

  func update(
    _ content: Content,
    size: CGSize,
    selected: Bool,
  ) {
    loadViewIfNeeded()

    if viewport != size {
      viewport = size
      host.view.bounds.size = size
      fit(size)
    }

    host.rootView = FittedContent(
      content: content,
      viewport: size
    ) { [weak self] measured in
      self?.fit(measured)
    }
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)

    scroll.setZoomScale(1, animated: false)
  }

  // Keep the SwiftUI layout proposal constant as UIKit scales the fitted
  // image bounds. Letterboxing should never add extra scrolling distance.
  private func fit(_ size: CGSize) {
    guard size.width > 0, size.height > 0, canvas.bounds.size != size else { return }
    canvas.bounds.size = size
    canvas.frame.origin = .zero
    host.view.center = CGPoint(x: size.width / 2, y: size.height / 2)
    scroll.contentSize = canvas.frame.size
    centerPhoto()
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    centerPhoto()
  }

  private func centerPhoto() {
    let x = max(0, (scroll.bounds.width - canvas.frame.width) / 2)
    let y = max(0, (scroll.bounds.height - canvas.frame.height) / 2)
    let inset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    guard scroll.contentInset != inset else { return }
    scroll.contentInset = inset
    if !scroll.isZooming && scroll.zoomScale == 1 {
      scroll.contentOffset = CGPoint(x: -x, y: -y)
    }
  }

  func viewForZooming(in scrollView: UIScrollView) -> UIView? {
    canvas
  }

  func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
    setLocked(true)
  }

  func scrollViewDidZoom(_ scrollView: UIScrollView) {
    centerPhoto()
    if !scroll.isZooming { setLocked(scroll.zoomScale > 1) }
  }

  func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
    setLocked(scale > 1)
  }

  private func setLocked(_ value: Bool) {
    guard locked != value else { return }
    locked = value
    // ???: This causes preventing to scroll to next page until bouncing stopped.
    scroll.panGestureRecognizer.minimumNumberOfTouches = value ? 1 : 2
  }

  @objc private func doubleTap(_ tap: UITapGestureRecognizer) {
    if scroll.zoomScale > 1 {
      scroll.setZoomScale(1, animated: true)
    } else {
      let point = tap.location(in: canvas)
      let width = scroll.bounds.width / 2.5
      let height = scroll.bounds.height / 2.5
      scroll.zoom(to: CGRect(
        x: point.x - width / 2, y: point.y - height / 2,
        width: width, height: height
      ), animated: true)
    }
  }
}

private struct CarouselSample: Identifiable {
  let id: Int
  let symbol: String
  let ratio: CGFloat
  let color: Color
}

#Preview("Photo carousel") {
  @Previewable @State var selection = 1

  let samples = [
    CarouselSample(id: 0, symbol: "mountain.2.fill", ratio: 1.5, color: .indigo),
    CarouselSample(id: 1, symbol: "sun.max.fill", ratio: 0.75, color: .orange),
    CarouselSample(id: 2, symbol: "moon.stars.fill", ratio: 1, color: .teal),
  ]
  PhotoCarousel(items: samples, selection: $selection) { sample in
    Rectangle()
      .fill(sample.color.gradient)
      .aspectRatio(sample.ratio, contentMode: .fit)
      .overlay {
        Image(systemName: sample.symbol)
          .resizable()
          .aspectRatio(contentMode: .fill)
          .frame(width: 100, height: 100, alignment: .center)
          .font(.system(size: 80))
          .foregroundStyle(.white)
      }
  }
  .background(.black)
  .overlay(alignment: .bottom) {
    Text("\(selection + 1) / \(samples.count)").foregroundStyle(.white)
  }
}

#endif
