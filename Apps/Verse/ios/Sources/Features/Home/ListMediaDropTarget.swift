//
//  ListMediaDropTarget.swift
//  Verse
//

#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension View {

  /// Accepts audio and video files dropped from other apps onto a `List`.
  ///
  /// On iPadOS, SwiftUI's `dropDestination` never receives drops from other
  /// apps over a List (FB24490454): the List's backing `UICollectionView`
  /// carries a built-in drop interaction that claims every drop session, then
  /// refuses the ones from outside the app, so no SwiftUI drop target — around
  /// the List, on its content, or on a row — is ever asked. This swaps that
  /// interaction for one that accepts media.
  ///
  /// The built-in interaction also drives `onMove` reordering, so it is put
  /// back while `isEnabled` is false.
  /// - Parameters:
  ///   - isEnabled: Whether drops are accepted; pass `false` during edit mode.
  ///   - action: Receives every dropped file once all are staged, in drop
  ///     order.
  func listMediaDropDestination(
    isEnabled: Bool,
    action: @escaping ([DroppedMediaFile]) -> Void
  ) -> some View {
    background(ListMediaDropInstaller(isEnabled: isEnabled, action: action))
  }
}

/// An invisible view placed behind the List that installs the drop interaction
/// on the List's collection view once both are in a window.
private struct ListMediaDropInstaller: UIViewRepresentable {
  let isEnabled: Bool
  let action: ([DroppedMediaFile]) -> Void

  func makeCoordinator() -> MediaDropInteractionDelegate {
    MediaDropInteractionDelegate()
  }

  func makeUIView(context: Context) -> InstallerView {
    InstallerView(dropInteraction: UIDropInteraction(delegate: context.coordinator))
  }

  func updateUIView(_ view: InstallerView, context: Context) {
    context.coordinator.action = action
    view.isDropEnabled = isEnabled
  }
}

private final class InstallerView: UIView {

  var isDropEnabled: Bool = false {
    didSet { applyInteractions() }
  }

  private let dropInteraction: UIDropInteraction
  private weak var collectionView: UICollectionView?
  /// The collection view's own drop interactions, kept to put back.
  private var builtInDropInteractions: [UIDropInteraction] = []

  init(dropInteraction: UIDropInteraction) {
    self.dropInteraction = dropInteraction
    super.init(frame: .zero)
    isUserInteractionEnabled = false
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    applyInteractions()
    if window != nil, collectionView == nil {
      // The List may add its collection view after this view joins the window.
      DispatchQueue.main.async { [weak self] in
        self?.applyInteractions()
      }
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    applyInteractions()
  }

  private func applyInteractions() {
    guard let collectionView = collectionView ?? findCollectionView() else { return }
    self.collectionView = collectionView

    if isDropEnabled {
      // Checked on every pass in case the List adds its interaction again.
      for case let interaction as UIDropInteraction in collectionView.interactions
      where interaction !== dropInteraction {
        collectionView.removeInteraction(interaction)
        builtInDropInteractions.append(interaction)
      }
      if dropInteraction.view == nil {
        collectionView.addInteraction(dropInteraction)
      }
    } else {
      guard dropInteraction.view != nil else { return }
      collectionView.removeInteraction(dropInteraction)
      for interaction in builtInDropInteractions {
        collectionView.addInteraction(interaction)
      }
      builtInDropInteractions = []
    }
  }

  /// Finds the List's collection view: this view is the List's background, so
  /// it is the nearest collection view enclosing or overlapping this view.
  private func findCollectionView() -> UICollectionView? {
    guard window != nil else { return nil }
    var ancestor = superview
    while let container = ancestor {
      if let match = container as? UICollectionView ?? firstCollectionView(in: container) {
        return match
      }
      ancestor = container.superview
    }
    return nil
  }

  private func firstCollectionView(in container: UIView) -> UICollectionView? {
    let ownFrame = convert(bounds, to: container)
    var queue = container.subviews
    while !queue.isEmpty {
      let view = queue.removeFirst()
      if let collectionView = view as? UICollectionView,
        collectionView.convert(collectionView.bounds, to: container).intersects(ownFrame)
      {
        return collectionView
      }
      queue.append(contentsOf: view.subviews)
    }
    return nil
  }
}

/// Accepts drops containing audio or video and stages each file before
/// handing the batch over.
private final class MediaDropInteractionDelegate: NSObject, UIDropInteractionDelegate {

  var action: ([DroppedMediaFile]) -> Void = { _ in }

  private let contentTypeIdentifiers = DroppedMediaFile.importedContentTypes().map(\.identifier)

  func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
    session.hasItemsConforming(toTypeIdentifiers: contentTypeIdentifiers)
  }

  func dropInteraction(
    _ interaction: UIDropInteraction,
    sessionDidUpdate session: UIDropSession
  ) -> UIDropProposal {
    UIDropProposal(operation: .copy)
  }

  func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
    let itemProviders = session.items.map(\.itemProvider).filter { itemProvider in
      contentTypeIdentifiers.contains { itemProvider.hasItemConformingToTypeIdentifier($0) }
    }
    Task {
      var droppedFiles: [DroppedMediaFile] = []
      for itemProvider in itemProviders {
        droppedFiles.append(await DroppedMediaFile.load(from: itemProvider))
      }
      action(droppedFiles)
    }
  }
}
#endif
