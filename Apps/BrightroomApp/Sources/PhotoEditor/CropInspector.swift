//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import SwiftUI

/// The inspector in crop mode: the crop panel beside the canvas, which edits
/// the crop.
///
/// - Aspect Ratio: a menu of `AspectRatioSelection`'s choices, and a
///   segmented control of the orientation a ratio is locked in, which
///   Freeform and Square disable.
/// - Rotation: Straighten, from -45° to 45° on the inspector's slider, and
///   Rotate Left and Rotate Right.
/// - Reset Crop, in the footer, where the adjustments have their Reset.
///
/// The controls set the canvas's crop inputs or send it commands through the
/// model. The canvas writes each completed crop operation, and the panel
/// follows the guide it reports, so a turn, a reset or the window's undo
/// shows here. The controls are disabled until the image has loaded.
///
/// It has the adjustment inspector's layout: cards with a headline title, 8
/// points apart in a column with 12-point margins, and a footer under a
/// divider.
struct CropInspector: View {

  private let model: PhotoEditorModel
  @Binding private var document: ImageEditorDocument
  private let isLoaded: Bool

  /// The controls are disabled until `isLoaded`.
  init(
    model: PhotoEditorModel,
    document: Binding<ImageEditorDocument>,
    isLoaded: Bool
  ) {
    self.model = model
    self._document = document
    self.isLoaded = isLoaded
  }

  var body: some View {
    let crop = model.crop

    VStack(spacing: 0) {
      ScrollView {
        VStack(spacing: 8) {
          Card(title: Text("Aspect Ratio", bundle: #bundle, comment: "The crop panel's section of the aspect ratio the crop is locked to, and VoiceOver's name for its menu.")) {
            aspectRatioControls(crop.aspectRatio)
          }

          Card(title: Text("Rotation", bundle: #bundle, comment: "The crop panel's section that straightens the photo and turns it a quarter.")) {
            straightenRow(crop.straightenAngle)

            rotateButtons
              .padding(.top, 4)
          }
        }
        .padding(12)
      }

      Divider()

      footer
    }
    .disabled(isLoaded == false)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("image-editor.crop")
  }

  /// The aspect ratio's menu, under the card's title, and its orientation at
  /// the row's trailing end.
  private func aspectRatioControls(_ selection: AspectRatioSelection) -> some View {
    HStack(spacing: 8) {
      Picker(selection: Binding { selection.choice } set: { model.selectAspectRatio($0) }) {
        // What follows the photo, then the ratios of numbers.
        ForEach([AspectRatioSelection.Choice.freeform, .original]) { choice in
          Text(choice.title(in: selection.orientation)).tag(choice)
        }

        Divider()

        ForEach(AspectRatioSelection.Choice.allCases.filter(\.isNumbered)) { choice in
          Text(choice.title(in: selection.orientation)).tag(choice)
        }
      } label: {
        Text("Aspect Ratio", bundle: #bundle, comment: "The crop panel's section of the aspect ratio the crop is locked to, and VoiceOver's name for its menu.")
      }
      .labelsHidden()
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityIdentifier("image-editor.crop.aspectRatio")

      Picker(selection: Binding { selection.orientation } set: { model.setAspectRatioOrientation($0) }) {
        ForEach(AspectRatioSelection.Orientation.allCases) { orientation in
          Image(systemName: orientation.symbolName)
            .accessibilityLabel(orientation.title)
            .help(orientation.title)
            .tag(orientation)
        }
      } label: {
        Text("Orientation", bundle: #bundle, comment: "VoiceOver's name for the crop panel's control of whether the aspect ratio is locked landscape or portrait.")
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .fixedSize()
      // The ratio of Freeform and Square is the same either way round.
      .disabled(selection.choice.hasOrientation == false)
      .accessibilityIdentifier("image-editor.crop.orientation")
    }
  }

  /// Straighten: a slider operation shows each angle on the canvas, and its
  /// end records the crop, which the canvas writes.
  private func straightenRow(_ angle: Angle?) -> some View {
    AdjustmentRow(
      title: String(localized: "Straighten", bundle: #bundle, comment: "The crop panel's slider that turns the photo by up to 45 degrees either way, to level it."),
      value: angle?.degrees ?? 0,
      range: PhotoEditorModel.straightenRange,
      neutralValue: 0,
      track: .plain,
      unit: .degrees,
      isEnabled: isLoaded,
      accessibilityIdentifier: "image-editor.crop.straighten",
      onChange: { model.previewStraightenAngle($0) },
      onEnd: { model.endStraightening(at: $0) },
      onDeferredEnd: { model.endStraightening() }
    )
  }

  /// Rotate Left and Rotate Right, a quarter turn each, as the Image menu's
  /// Rotate Counterclockwise and Rotate Clockwise.
  private var rotateButtons: some View {
    HStack(spacing: 8) {
      Button {
        model.rotate(.counterclockwise, in: $document)
      } label: {
        Label {
          Text("Rotate Left", bundle: #bundle, comment: "The crop panel's button that turns the photo a quarter counterclockwise.")
        } icon: {
          Image(systemName: "rotate.left")
        }
        .frame(maxWidth: .infinity)
      }
      .help(String(localized: "Rotate Left (⌘R)", bundle: #bundle, comment: "The tooltip of the crop panel's Rotate Left button, which names its key."))
      .accessibilityIdentifier("image-editor.crop.rotateLeft")

      Button {
        model.rotate(.clockwise, in: $document)
      } label: {
        Label {
          Text("Rotate Right", bundle: #bundle, comment: "The crop panel's button that turns the photo a quarter clockwise.")
        } icon: {
          Image(systemName: "rotate.right")
        }
        .frame(maxWidth: .infinity)
      }
      .help(String(localized: "Rotate Right (⌥⌘R)", bundle: #bundle, comment: "The tooltip of the crop panel's Rotate Right button, which names its key."))
      .accessibilityIdentifier("image-editor.crop.rotateRight")
    }
  }

  /// Reset Crop: the whole photo, level, unturned and unlocked, enabled while
  /// there is something to reset.
  private var footer: some View {
    Button {
      model.resetCrop()
    } label: {
      Text("Reset Crop", bundle: #bundle, comment: "The crop panel's button that returns the crop to the whole photo, level and unturned, and unlocks its aspect ratio.")
        .frame(maxWidth: .infinity)
    }
    .disabled(model.canResetCrop(in: document) == false)
    .accessibilityIdentifier("image-editor.crop.reset")
    .padding(12)
  }
}

extension CropInspector {

  /// A section of the crop panel: the adjustment cards' group box, header
  /// height, title and margins, without their expansion and switch, which a
  /// crop section has no use for.
  private struct Card<Content: View>: View {

    private let title: Text
    private let content: Content

    init(title: Text, @ViewBuilder content: () -> Content) {
      self.title = title
      self.content = content()
    }

    var body: some View {
      GroupBox {
        VStack(alignment: .leading, spacing: 8) {
          title
            .font(.headline)
            .frame(height: 24)
            .accessibilityAddTraits(.isHeader)

          VStack(alignment: .leading, spacing: 4) {
            content
          }
          // 13 points from the card's bottom, with the group box's 5.
          .padding(.bottom, 8)
        }
        // 13 points from the card's sides, with the group box's 5.
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .accessibilityElement(children: .contain)
    }
  }
}

// MARK: - Formatting Helpers

extension AspectRatioSelection.Choice {

  /// Whether the choice is a ratio of numbers, Square included: the menu
  /// lists these after Freeform and Original, which follow the photo.
  fileprivate var isNumbered: Bool {
    switch self {
    case .freeform, .original:
      false
    case .square, .ratio:
      true
    }
  }

  /// The choice's name in the menu: a ratio's terms in `orientation`, such
  /// as "16:9" or "9:16". Internal for the tests, which cannot read the menu
  /// SwiftUI draws.
  func title(in orientation: AspectRatioSelection.Orientation) -> String {
    switch self {
    case .freeform:
      return String(localized: "Freeform", bundle: #bundle, comment: "The crop panel's aspect ratio that leaves the crop free.")
    case .original:
      return String(localized: "Original", bundle: #bundle, comment: "The photo without its edits: the badge over the photo while it shows the original, which VoiceOver announces, and the filter strip's first tile, which removes the filter. Also the crop panel's aspect ratio of the photo's own proportions.")
    case .square:
      return String(localized: "Square", bundle: #bundle, comment: "The crop panel's aspect ratio of a square crop.")
    case .ratio(let ratio):
      let (long, short) = ratio.terms
      let (width, height) = switch orientation {
      case .landscape:
        (long, short)
      case .portrait:
        (short, long)
      }
      return String(localized: "\(width):\(height)", bundle: #bundle, comment: "An aspect ratio of the crop panel: its width, a colon, and its height, such as 16:9.")
    }
  }
}

extension AspectRatioSelection.Orientation {

  /// The orientation's name: VoiceOver's and the tooltip of its segment.
  fileprivate var title: String {
    switch self {
    case .landscape:
      String(localized: "Landscape", bundle: #bundle, comment: "The crop panel's orientation of an aspect ratio that is wider than tall.")
    case .portrait:
      String(localized: "Portrait", bundle: #bundle, comment: "The crop panel's orientation of an aspect ratio that is taller than wide.")
    }
  }

  fileprivate var symbolName: String {
    switch self {
    case .landscape:
      "rectangle"
    case .portrait:
      "rectangle.portrait"
    }
  }
}
