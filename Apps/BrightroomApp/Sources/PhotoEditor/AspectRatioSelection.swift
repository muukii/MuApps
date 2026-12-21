//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import CoreGraphics

/// The crop panel's aspect ratio: a choice, and the orientation its ratio is
/// locked in.
///
/// Ported from the iOS editor's private `AspectRatioSelection`
/// (FluidGroup/Brightroom, `Sources/BrightroomUI/iOS/ImageEditor/ImageEditorContent.swift`):
/// the same choices, Original locked to the image's own ratio in either
/// orientation, and the same rule for following the lock the canvas reports,
/// which keeps Original when the canvas turns its ratio. On the Mac the
/// orientation is a value of its own, so a menu shows the choices and a
/// segmented control the orientation.
struct AspectRatioSelection: Equatable, Sendable {

  /// The aspect ratios the crop panel offers.
  enum Choice: Hashable, CaseIterable, Identifiable, Sendable {
    case freeform
    /// The image's own ratio.
    case original
    case square
    case ratio(Ratio)

    /// The choices in the menu's order.
    static var allCases: [Choice] {
      [.freeform, .original, .square] + Ratio.allCases.map(Choice.ratio)
    }

    var id: Self { self }

    /// The choice's ratio in landscape; nil for Freeform. Original's is the
    /// image's own ratio, `original`, in landscape.
    func landscapeRatio(original: AspectRatio) -> AspectRatio? {
      switch self {
      case .freeform:
        nil
      case .original:
        Orientation.landscape.orient(original)
      case .square:
        .square
      case .ratio(let ratio):
        AspectRatio(width: CGFloat(ratio.terms.width), height: CGFloat(ratio.terms.height))
      }
    }

    /// Whether the choice's ratio differs between orientations: not for
    /// Freeform and Square.
    var hasOrientation: Bool {
      switch self {
      case .freeform, .square:
        false
      case .original, .ratio:
        true
      }
    }

    /// Whether `lock` is the choice's ratio, in either orientation.
    func matches(_ lock: AspectRatio, original: AspectRatio) -> Bool {
      guard let ratio = landscapeRatio(original: original) else {
        return false
      }
      return lock == ratio || lock == ratio.swapped()
    }
  }

  /// A ratio the panel names by its terms, such as 16:9: the iOS editor's
  /// list.
  enum Ratio: CaseIterable, Sendable {
    case sixteenByNine
    case tenByEight
    case sevenByFive
    case fourByThree
    case fiveByThree
    case threeByTwo

    /// The terms in landscape, such as 16 and 9.
    var terms: (width: Int, height: Int) {
      switch self {
      case .sixteenByNine:
        (16, 9)
      case .tenByEight:
        (10, 8)
      case .sevenByFive:
        (7, 5)
      case .fourByThree:
        (4, 3)
      case .fiveByThree:
        (5, 3)
      case .threeByTwo:
        (3, 2)
      }
    }
  }

  enum Orientation: CaseIterable, Identifiable, Sendable {
    case landscape
    case portrait

    var id: Self { self }

    /// The orientation of a ratio or size: portrait when it is taller than
    /// wide, and landscape otherwise, square included.
    init(width: CGFloat, height: CGFloat) {
      if height > width {
        self = .portrait
      } else {
        self = .landscape
      }
    }

    /// `ratio` in this orientation.
    func orient(_ ratio: AspectRatio) -> AspectRatio {
      switch self {
      case .landscape:
        if ratio.height > ratio.width {
          ratio.swapped()
        } else {
          ratio
        }
      case .portrait:
        if ratio.width > ratio.height {
          ratio.swapped()
        } else {
          ratio
        }
      }
    }

    /// The other orientation: an output turned a quarter.
    var turned: Orientation {
      switch self {
      case .landscape:
        .portrait
      case .portrait:
        .landscape
      }
    }
  }

  var choice: Choice = .freeform

  /// The orientation the choice's ratio is locked in. For a choice without an
  /// orientation (Freeform, Square), the orientation of the crop's output,
  /// which a ratio picked next is locked in.
  var orientation: Orientation = .landscape

  /// The ratio the crop is locked to over an image of `original` proportions;
  /// nil for Freeform.
  func lockedAspectRatio(original: AspectRatio) -> AspectRatio? {
    choice.landscapeRatio(original: original).map(orientation.orient)
  }

  /// Takes the lock the canvas reports, as the iOS editor's selection syncs
  /// with it: nil is Freeform; a ratio that is the choice's in the other
  /// orientation, such as Original after a turn, keeps the choice and turns
  /// the orientation; any other ratio selects the first choice it is.
  ///
  /// The canvas reports the lock it was given, turned or cleared, so a lock
  /// that is no choice's does not arrive; it would select Freeform.
  mutating func follow(_ lock: AspectRatio?, original: AspectRatio) {
    guard lockedAspectRatio(original: original) != lock else {
      return
    }
    guard let lock else {
      choice = .freeform
      return
    }
    if choice.matches(lock, original: original) == false {
      choice = Choice.allCases.first { $0.matches(lock, original: original) } ?? .freeform
    }
    orientation = Orientation(width: lock.width, height: lock.height)
  }

  /// Takes the orientation of the crop's output, of `size`, for a choice
  /// without one, so that a ratio picked next keeps the crop's orientation.
  mutating func followOutput(size: CGSize) {
    guard choice.hasOrientation == false else {
      return
    }
    orientation = Orientation(width: size.width, height: size.height)
  }

  /// Turns the orientation with an output turned a quarter.
  mutating func turn() {
    orientation = orientation.turned
  }
}
