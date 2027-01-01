//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import FargMedia
import SwiftUI

/// Presents one color-space selector with choices nested under their vendor.
///
/// The menu accepts either complete descriptors used by an editor session or
/// stable descriptor identifiers used by persisted LUT contracts. Callers keep
/// ownership of the selection while this view owns hierarchy and checkmarks.
struct ColorSpaceSelectionMenu<Selection: Equatable>: View {

  private let title: LocalizedStringKey
  private let selection: Binding<Selection?>
  private let colorSpaces: [ColorSpaceDescriptor]
  private let noSelectionTitle: LocalizedStringKey
  private let selectionValue: (ColorSpaceDescriptor) -> Selection

  private init(
    _ title: LocalizedStringKey,
    selection: Binding<Selection?>,
    colorSpaces: [ColorSpaceDescriptor],
    noSelectionTitle: LocalizedStringKey,
    selectionValue: @escaping (ColorSpaceDescriptor) -> Selection
  ) {
    self.title = title
    self.selection = selection
    self.colorSpaces = colorSpaces
    self.noSelectionTitle = noSelectionTitle
    self.selectionValue = selectionValue
  }

  var body: some View {
    Menu {
      Button {
        selection.wrappedValue = nil
      } label: {
        ColorSpaceMenuSelectionLabel(
          title: noSelectionTitle,
          isSelected: selectedColorSpace == nil
        )
      }

      Divider()

      ForEach(ColorSpaceDescriptor.vendors(in: colorSpaces)) { vendor in
        Menu {
          ForEach(vendor.colorSpaces(in: colorSpaces)) { colorSpace in
            Button {
              selection.wrappedValue = selectionValue(colorSpace)
            } label: {
              ColorSpaceMenuOptionLabel(
                colorSpace: colorSpace,
                isSelected: colorSpace == selectedColorSpace
              )
            }
          }
        } label: {
          Text(vendor.name)
        }
      }
    } label: {
      LabeledContent {
        if let selectedColorSpace {
          Text(selectedColorSpace.name)
        } else {
          Text(noSelectionTitle)
        }
      } label: {
        Text(title)
      }
    }
  }

  private var selectedColorSpace: ColorSpaceDescriptor? {
    guard let selectedValue = selection.wrappedValue else { return nil }
    return colorSpaces.first {
      selectionValue($0) == selectedValue
    }
  }
}

extension ColorSpaceSelectionMenu where Selection == ColorSpaceDescriptor {

  /// Creates a menu bound directly to an in-memory color-space descriptor.
  init(
    _ title: LocalizedStringKey,
    selection: Binding<ColorSpaceDescriptor?>,
    colorSpaces: [ColorSpaceDescriptor],
    noSelectionTitle: LocalizedStringKey
  ) {
    self.init(
      title,
      selection: selection,
      colorSpaces: colorSpaces,
      noSelectionTitle: noSelectionTitle,
      selectionValue: { $0 }
    )
  }
}

extension ColorSpaceSelectionMenu
where Selection == ColorSpaceDescriptor.ID {

  /// Creates a menu bound to the stable identifier persisted with a LUT.
  init(
    _ title: LocalizedStringKey,
    selectionID: Binding<ColorSpaceDescriptor.ID?>,
    colorSpaces: [ColorSpaceDescriptor],
    noSelectionTitle: LocalizedStringKey
  ) {
    self.init(
      title,
      selection: selectionID,
      colorSpaces: colorSpaces,
      noSelectionTitle: noSelectionTitle,
      selectionValue: \.id
    )
  }
}

/// Displays the root-level empty selection and its current checkmark.
private struct ColorSpaceMenuSelectionLabel: View {

  let title: LocalizedStringKey
  let isSelected: Bool

  var body: some View {
    if isSelected {
      Label {
        Text(title)
      } icon: {
        Image(systemName: "checkmark")
      }
    } else {
      Text(title)
    }
  }
}

/// Displays one descriptor name and its current checkmark.
private struct ColorSpaceMenuOptionLabel: View {

  let colorSpace: ColorSpaceDescriptor
  let isSelected: Bool

  var body: some View {
    if isSelected {
      Label {
        Text(colorSpace.name)
      } icon: {
        Image(systemName: "checkmark")
      }
    } else {
      Text(colorSpace.name)
    }
  }
}
