import CoreGraphics
import Foundation

/// The sheets a poster can be printed on, after the two shapes of picture on Instagram.
nonisolated enum PosterFormat: String, CaseIterable, Identifiable {
  /// 9:16, as tall as a phone.
  case story
  /// 4:5, the tallest that every way of posting takes.
  case post

  static let storageKey = "posterFormat"

  var id: Self { self }

  var title: LocalizedStringResource {
    switch self {
    case .story: "Story"
    case .post: "Post"
    }
  }

  /// In points, three pixels of the finished file each. Both are equally wide.
  var size: CGSize {
    switch self {
    case .story: CGSize(width: 720, height: 1_280)
    case .post: CGSize(width: 720, height: 900)
    }
  }

  /// The part of the sheet for type, inside of `margin`.
  ///
  /// Instagram covers about 250 of a story's 1,920 pixels at the top and at the bottom
  /// with its own controls. Only light and paper reach there.
  func area(margin: CGFloat) -> CGRect {
    let covered: CGFloat =
      switch self {
      case .story: 176
      case .post: 0
      }
    return CGRect(origin: .zero, size: size).insetBy(dx: margin, dy: max(margin, covered))
  }
}
