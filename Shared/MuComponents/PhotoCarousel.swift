import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Pages through exactly the supplied items. The host provides aspect-fitted
/// content, a valid selected ID, and any navigation or presentation controls.
public struct PhotoCarousel<Item: Identifiable, Content: View>: View {

  private let items: [Item]
  @Binding private var selection: Item.ID
  private let content: (Item) -> Content
  @State private var zoomedID: Item.ID?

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
        LazyHStack(spacing: 0) {
          ForEach(items) { item in
            CarouselPage(size: viewport.size, selected: item.id == selection) { locked in
              if locked {
                zoomedID = item.id
              } else if zoomedID == item.id {
                zoomedID = nil
              }
            } content: {
              content(item)
            }
            .frame(width: viewport.size.width, height: viewport.size.height)
            .id(item.id)
          }
        }
        .scrollTargetLayout()
      }
      .scrollIndicators(.hidden)
      .scrollTargetBehavior(.paging)
      .scrollPosition(id: Binding(
        get: { selection },
        set: { if let id = $0 { selection = id } }
      ), anchor: .center)
      .scrollDisabled(zoomedID == selection)
      .onChange(of: selection) { zoomedID = nil }
    }
  }
}

#if os(iOS)
private struct CarouselPage<Content: View>: UIViewControllerRepresentable {
  let size: CGSize
  let selected: Bool
  let lockPaging: (Bool) -> Void
  @ViewBuilder let content: () -> Content

  func makeUIViewController(context: Context) -> ZoomController<Content> {
    ZoomController()
  }

  func updateUIViewController(_ controller: ZoomController<Content>, context: Context) {
    controller.update(content(), size: size, selected: selected, lockPaging: lockPaging)
  }
}

private struct FittedPhoto<Content: View>: View {
  let content: Content
  let viewport: CGSize
  let measured: (CGSize) -> Void

  var body: some View {
    content
      .onGeometryChange(for: CGSize.self, of: { $0.size }, action: measured)
      .frame(width: viewport.width, height: viewport.height)
  }
}

private final class ZoomController<Content: View>: UIViewController, UIScrollViewDelegate {
  private let scroll = UIScrollView()
  private let canvas = UIView()
  private let host = UIHostingController<FittedPhoto<Content>?>(rootView: nil)
  private var viewport = CGSize.zero
  private var lockPaging: ((Bool) -> Void)?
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

  func update(_ content: Content, size: CGSize, selected: Bool, lockPaging: @escaping (Bool) -> Void) {
    loadViewIfNeeded()
    self.lockPaging = lockPaging
    if !selected || viewport != size {
      scroll.setZoomScale(1, animated: false)
    }
    if viewport != size {
      viewport = size
      host.view.bounds.size = size
      fit(size)
    }
    host.rootView = FittedPhoto(content: content, viewport: size) { [weak self] measured in
      self?.fit(measured)
    }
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

  func viewForZooming(in scrollView: UIScrollView) -> UIView? { canvas }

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
    scroll.panGestureRecognizer.minimumNumberOfTouches = value ? 1 : 2
    lockPaging?(value)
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
#else
private struct CarouselPage<Content: View>: View {
  let size: CGSize
  let selected: Bool
  let lockPaging: (Bool) -> Void
  @ViewBuilder let content: () -> Content

  @State private var fitted: CGSize = .zero
  @State private var scale: CGFloat = 1
  @State private var position = ScrollPosition(point: .zero)
  @State private var offset: CGPoint = .zero
  @State private var pinchOffset: CGPoint?
  @State private var pinching = false
  @State private var tapTarget: CGPoint?
  @State private var previousMagnification: CGFloat = 1

  var body: some View {
    let canvas = canvasSize(at: scale)
    ScrollView([.horizontal, .vertical]) {
      content()
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { fitted = $0 }
        .frame(width: size.width, height: size.height)
        .scaleEffect(scale)
        .frame(width: canvas.width, height: canvas.height)
    }
    .scrollIndicators(.hidden)
    .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
    .scrollPosition($position)
    .onScrollGeometryChange(for: CGSize.self, of: { $0.contentSize }) { _, actual in
      // A double tap can request an offset before the scrollable area exists.
      guard let tapTarget, abs(actual.width - canvas.width) < 1,
        abs(actual.height - canvas.height) < 1 else { return }
      position.scrollTo(point: tapTarget)
      self.tapTarget = nil
    }
    .onScrollGeometryChange(for: CGPoint.self, of: { $0.contentOffset }) { _, value in
      offset = value
    }
    // Override the outer pager's disabled environment only for the enlarged image.
    .environment(\.isScrollEnabled, selected && scale > 1 && !pinching)
    .contentShape(Rectangle())
    .simultaneousGesture(MagnifyGesture().onChanged { value in
      pinching = true
      move(.zero, value.magnification / previousMagnification, value.startLocation)
      previousMagnification = value.magnification
    }.onEnded { _ in
      pinching = false
      previousMagnification = 1
    })
    .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { tap in
      if scale > 1 {
        reset()
      } else {
        move(.zero, 2.5, tap.location)
      }
    })
    .onChange(of: pinching) { if !pinching { pinchOffset = nil } }
    .onChange(of: pinching || scale > 1) { _, locked in lockPaging(locked) }
    .onChange(of: selected) { if !selected { reset() } }
    .onChange(of: size) { reset() }
  }

  private func reset() {
    scale = 1
    tapTarget = nil
    pinchOffset = nil
    position.scrollTo(point: .zero)
  }

  private func canvasSize(at scale: CGFloat) -> CGSize {
    CGSize(
      width: max(size.width, fitted.width * scale),
      height: max(size.height, fitted.height * scale)
    )
  }

  private func move(_ translation: CGSize, _ magnification: CGFloat, _ anchor: CGPoint) {
    let next = min(5, max(1, scale * magnification))
    let before = canvasSize(at: scale)
    let after = canvasSize(at: next)
    let ratio = next / scale
    // Geometry updates can trail gesture events. Integrate from the last
    // requested position while pinching, then resume tracking native scrolling.
    let origin = pinchOffset ?? offset
    let x = (origin.x + anchor.x - before.width / 2) * ratio + after.width / 2
    let y = (origin.y + anchor.y - before.height / 2) * ratio + after.height / 2
    let target = CGPoint(
      x: min(after.width - size.width, max(0, x - anchor.x - translation.width)),
      y: min(after.height - size.height, max(0, y - anchor.y - translation.height))
    )
    scale = next
    if pinching {
      pinchOffset = target
      tapTarget = nil
      position.scrollTo(point: target)
    } else {
      tapTarget = target
    }
  }
}

#endif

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
          .font(.system(size: 80))
          .foregroundStyle(.white)
      }
  }
  .background(.black)
  .overlay(alignment: .bottom) {
    Text("\(selection + 1) / \(samples.count)").foregroundStyle(.white)
  }
}
