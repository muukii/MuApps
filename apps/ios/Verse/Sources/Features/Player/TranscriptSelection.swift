#if os(iOS)
import SwiftUI
import UIKit
import VerseLibrary

/// Keep the original list mounted so the press can continue across cue boundaries.
struct TranscriptSelection: UIViewRepresentable {
  struct Start {
    let cues: [Subtitle.Cue]
    let index: Int
    let range: NSRange
    let origin: CGPoint
    let gesture: UILongPressGestureRecognizer
  }

  let start: Start

  func makeUIView(context: Context) -> TranscriptView {
    let view = TranscriptView(usingTextLayoutManager: false)
    view.isEditable = false
    view.addInteraction(view.copyMenu)
    view.backgroundColor = .clear
    view.textContainer.lineFragmentPadding = 0
    view.textContainerInset = UIEdgeInsets(top: 4, left: 60, bottom: 80, right: 62)
    let style = NSMutableParagraphStyle()
    style.lineSpacing = 10
    style.paragraphSpacing = 20
    let lines = start.cues.map {
      SelectableSubtitleTextView.Content(text: $0.decodedText, wordTimings: $0.wordTimings).displayText
    }
    let offset = lines.prefix(start.index).reduce(0) { $0 + $1.utf16.count + 1 }
    view.attributedText = NSAttributedString(
      string: lines.joined(separator: "\n"),
      attributes: [.font: UIFont.systemFont(ofSize: 18, weight: .bold),
                   .foregroundColor: UIColor.appAccent, .paragraphStyle: style]
    )
    view.initialRange = NSRange(location: offset + start.range.location, length: start.range.length)
    view.initialOrigin = start.origin
    view.press = start.gesture
    start.gesture.addTarget(view, action: #selector(TranscriptView.extendSelection(_:)))
    return view
  }

  func updateUIView(_ view: TranscriptView, context: Context) {}

  static func dismantleUIView(_ view: TranscriptView, coordinator: Void) {
    view.press?.removeTarget(view, action: #selector(TranscriptView.extendSelection(_:)))
  }

  final class TranscriptView: UITextView, UIEditMenuInteractionDelegate {
    lazy var copyMenu = UIEditMenuInteraction(delegate: self)

    func editMenuInteraction(
      _ interaction: UIEditMenuInteraction,
      menuFor configuration: UIEditMenuConfiguration,
      suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
      UIMenu(children: [
        UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
          guard let self, let range = selectedTextRange else { return }
          UIPasteboard.general.string = text(in: range)
        }
      ])
    }

    var initialRange = NSRange()
    var initialOrigin: CGPoint?
    weak var press: UILongPressGestureRecognizer?

    override func layoutSubviews() {
      super.layoutSubviews()
      guard window != nil, bounds.height > 0, let origin = initialOrigin else { return }
      initialOrigin = nil
      becomeFirstResponder()
      selectedRange = initialRange
      DispatchQueue.main.async { [weak self] in
        self?.alignSelection(to: origin)
      }
    }

    private func alignSelection(to origin: CGPoint) {
      layoutManager.ensureLayout(for: textContainer)
      guard let range = selectedTextRange else { return }
      let delta = convert(firstRect(for: range).origin, to: nil).y - origin.y
      let limit = max(0, contentSize.height - bounds.height)
      setContentOffset(CGPoint(x: 0, y: min(limit, max(0, contentOffset.y + delta))), animated: false)
      if press?.state != .began && press?.state != .changed {
        showMenu()
      }
    }

    private func showMenu() {
      guard let range = selectedTextRange else { return }
      let rect = firstRect(for: range)
      let configuration = UIEditMenuConfiguration(identifier: nil, sourcePoint: CGPoint(x: rect.midX, y: rect.midY))
      copyMenu.presentEditMenu(with: configuration)
    }

    @objc func extendSelection(_ gesture: UILongPressGestureRecognizer) {
      guard gesture.state == .changed || gesture.state == .ended,
        let position = closestPosition(to: gesture.location(in: self))
      else { return }
      let index = offset(from: beginningOfDocument, to: position)
      let lower = min(initialRange.location, index)
      let upper = max(NSMaxRange(initialRange), index)
      selectedRange = NSRange(location: lower, length: upper - lower)
      if gesture.state == .ended {
        DispatchQueue.main.async { [weak self] in self?.showMenu() }
      }
    }
  }
}
#endif
