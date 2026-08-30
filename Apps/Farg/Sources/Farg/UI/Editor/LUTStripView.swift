//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import StateGraph
import SwiftUI
import ToneCurveCore

/// A horizontal LUT selector rendered from the latest stopped source frame.
///
/// The source stays fixed while video playback continues. This keeps the
/// selector useful without evaluating every LUT for every playback frame.
struct LUTStripView: View {

  let library: LUTLibrary
  let source: LUTPreviewSourceImage?
  let whiteBalance: WhiteBalanceAdjustment
  let exposure: ExposureAdjustment
  var toneCurve: ToneCurveEditorValue = .neutral
  var lutInputColorSpace: ColorSpaceDescriptor? = nil
  let _selectedLUTID: Stored<LUT.ID?>

  private var selectedLUTID: LUT.ID? {
    _selectedLUTID.wrappedValue
  }

  var body: some View {
    HorizontalFolderView(
      items: rootItems,
      initialPath: selectedFolderPath,
      itemView: itemView,
      folderView: { name in
        LUTFolderCell(title: name)
      }
    )
    // Selection invalidates retained cells; only a new tree resets navigation.
    .id(library.revision)
  }

  /// The top-level selector entries keep linked LUTs out of the flat root.
  private var rootItems: [FileSystemNode<LUTStripItem>] {
    let importedItems = library.importedLUTs.map {
      FileSystemNode<LUTStripItem>.file(id: "lut:\($0.id)", value: .lut($0))
    }
    let linkedFolderItems = library.linkedFolderCollections.map { collection in
      FileSystemNode<LUTStripItem>.directory(
        .init(
          id: collection.id,
          name: collection.name,
          contents: folderContents(
            luts: collection.luts,
            folders: collection.folders
          )
        )
      )
    }
    return FileSystemNode.ordered(
      linkedFolderItems
        + [.file(id: "original", value: .original)]
        + importedItems
    )
  }

  /// Converts the persisted linked-folder projection into navigable entries.
  private func folderContents(
    luts: [LUT],
    folders: [LUTFolderNode]
  ) -> [FileSystemNode<LUTStripItem>] {
    let lutItems = luts.map { lut in
      FileSystemNode<LUTStripItem>.file(id: "lut:\(lut.id)", value: .lut(lut))
    }
    let folderItems = folders.map { folder in
      FileSystemNode<LUTStripItem>.directory(
        .init(
          id: folder.id,
          name: folder.name,
          contents: folderContents(
            luts: folder.luts,
            folders: folder.folders
          )
        )
      )
    }
    return FileSystemNode.ordered(folderItems + lutItems)
  }

  /// The stable directory path containing the selected linked LUT.
  private var selectedFolderPath: [String] {
    guard
      let selectedLUTID,
      let selectedLUT = library.lut(id: selectedLUTID),
      let origin = selectedLUT.linkedFolderOrigin,
      let collection = library.linkedFolderCollections.first(
        where: { $0.id == origin.folderID }
      )
    else {
      return []
    }

    let components = origin.relativePath
      .split(separator: "/", omittingEmptySubsequences: true)
      .map(String.init)
    guard components.isEmpty == false else { return [] }

    let directoryComponents = Array(components.dropLast())
    let nestedFolderIDs = directoryComponents.indices.map { index in
      let relativePath = directoryComponents[...index].joined(separator: "/")
      return "\(origin.folderID):\(relativePath)"
    }
    return [collection.id] + nestedFolderIDs
  }

  @ViewBuilder
  private func itemView(for item: LUTStripItem) -> some View {
    switch item {
    case .original:
      OriginalCell(
        title: "No LUT",
        source: source,
        library: library,
        whiteBalance: whiteBalance,
        exposure: exposure,
        toneCurve: toneCurve,
        lutInputColorSpace: lutInputColorSpace,
        isSelected: selectedLUTID == nil
      ) {
        _selectedLUTID.wrappedValue = nil
      }
//      .frame(height: 200)

    case .lut(let lut):
      let warningReason = warningReason(for: lut)
      let unavailableReason = unavailableReason(for: lut)
      LUTPreviewCell(
        title: lut.name,
        subtitle:
          warningReason ?? unavailableReason ?? availableSubtitle(for: lut),
        source: source,
        lut: unavailableReason == nil ? lut : nil,
        library: library,
        whiteBalance: whiteBalance,
        exposure: exposure,
        toneCurve: toneCurve,
        lutInputColorSpace: lutInputColorSpace,
        warningReason: warningReason,
        unavailableReason: unavailableReason,
        isSelected: selectedLUTID == lut.id
      ) {
        guard unavailableReason == nil else { return }
        _selectedLUTID.wrappedValue = lut.id
      }
    }
  }

  // TODO: looks performance bad
  private func originLabel(for lut: LUT) -> String? {
    guard let origin = lut.linkedFolderOrigin else {
      return nil
    }
    let rootName = library.linkedFolders.first {
      $0.id == origin.folderID
    }?.displayName
    let parent = URL(filePath: origin.relativePath)
      .deletingLastPathComponent()
      .path(percentEncoded: false)
    let components = [rootName, parent == "." ? nil : parent]
      .compactMap { $0 }
      .filter { $0.isEmpty == false }
    return components.isEmpty ? "Linked" : components.joined(separator: " / ")
  }

  private func availableSubtitle(for lut: LUT) -> String? {
    if lut.resolvedColorSpaceContract?.requiresFinalRec709Transform == true {
      return "Final Rec.709 Transform"
    }
    return originLabel(for: lut)
  }

  private func unavailableReason(for lut: LUT) -> String? {
    switch lut.colorSpaceContractStatus {
    case .unknown:
      nil
    case .needsReview:
      "Needs Review"
    case .unsupportedInput:
      "Unsupported Input"
    case .unsupportedOutput:
      "Output Transform"
    case .ready:
      nil
    }
  }

  private func warningReason(for lut: LUT) -> String? {
    switch lut.editorDiagnostic {
    case .unknown:
      "Input/Output Unknown"
    case .finalRec709Transform, nil:
      nil
    }
  }
}

/// A root or leaf entry displayed by the hierarchical LUT selector.
private enum LUTStripItem: Hashable {
  case original
  case lut(LUT)
}

/// One linked-folder directory in the editor's horizontal navigation stack.
private struct LUTFolderCell: View {

  let title: String

  var body: some View {
    VStack(spacing: 7) {
      ZStack {
        RoundedRectangle(cornerRadius: 8)
          .foregroundStyle(.quaternary)
        Image(systemName: "folder.fill")
          .resizable()
          .frame(width: 16, height: 16)
          .foregroundStyle(.tint)
      }
      .aspectRatio(contentMode: .fit)

      Text(title)
        .font(.caption)
        .foregroundStyle(.primary)
        .lineLimit(1)
    }
    .frame(width: 50)
    .contentShape(Rectangle())
  }
}

private struct OriginalCell: View {

  let title: String
  let source: LUTPreviewSourceImage?
  let library: LUTLibrary
  let whiteBalance: WhiteBalanceAdjustment
  let exposure: ExposureAdjustment
  let toneCurve: ToneCurveEditorValue
  let lutInputColorSpace: ColorSpaceDescriptor?
  let isSelected: Bool
  let action: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 7) {
        LUTPreviewImageView(
          source: source,
          lut: nil,
          library: library,
          whiteBalance: whiteBalance,
          exposure: exposure,
          toneCurve: toneCurve,
          lutInputColorSpace: lutInputColorSpace
        )
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .selectionOverlay(isSelected: isSelected)
        .aspectRatio(1, contentMode: .fill)

        Text(title)
          .font(.caption.weight(isSelected ? .semibold : .regular))
          .foregroundStyle(.primary)
          .lineLimit(1)
      }
      .frame(width: 50)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

/// One preview-backed LUT choice in the editor.
private struct LUTPreviewCell: View {

  let title: String
  let subtitle: String?
  let source: LUTPreviewSourceImage?
  let lut: LUT?
  // TODO: shold not have this directly
  let library: LUTLibrary
  let whiteBalance: WhiteBalanceAdjustment
  let exposure: ExposureAdjustment
  let toneCurve: ToneCurveEditorValue
  let lutInputColorSpace: ColorSpaceDescriptor?
  let warningReason: String?
  let unavailableReason: String?
  let isSelected: Bool
  let action: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 7) {
        LUTPreviewImageView(
          source: source,
          lut: lut,
          library: library,
          whiteBalance: whiteBalance,
          exposure: exposure,
          toneCurve: toneCurve,
          lutInputColorSpace: lutInputColorSpace
        )
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
          if unavailableReason != nil {
            ZStack {
              Color.black.opacity(0.32)
              Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.white)
            }
          }
        }
        .overlay(alignment: .topTrailing) {
          if warningReason != nil {
            Image(systemName: "exclamationmark.triangle.fill")
              .font(.caption2)
              .foregroundStyle(.orange)
              .padding(5)
              .background(.ultraThinMaterial, in: Circle())
              .padding(3)
              .accessibilityHidden(true)
          }
        }
        .selectionOverlay(isSelected: isSelected)
        .aspectRatio(1, contentMode: .fill)

        VStack(alignment: .leading, spacing: 1) {
          Text(title)
            .font(.caption.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(.primary)
            .lineLimit(1)

          if let subtitle {
            Text(subtitle)
              .font(.caption2)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          } else if source == nil {
            Text("Pause to preview")
              .font(.caption2)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
        }
      }
      .frame(width: 50)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(unavailableReason != nil)
    .opacity(unavailableReason == nil ? 1 : 0.72)
    .accessibilityLabel(title)
    .accessibilityValue(subtitle ?? "")
    .accessibilityHint(accessibilityHint)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private var accessibilityHint: LocalizedStringResource {
    if unavailableReason != nil {
      return "Configure this LUT in Settings before selecting it"
    }
    if warningReason != nil {
      return "Selects this LUT with an unresolved color-space warning"
    }
    return "Selects this LUT"
  }
}

#Preview("LUT strip") {
  @Previewable let _selectedLUTID: Stored<LUT.ID?> = .init(wrappedValue: nil)
  @Previewable @State var previewModels = LUTPreviewModelStore()
  let library = LUTLibrary()
  let source = LUTPreviewSampleLibrary.makePreviewSource()

  LUTStripView(
    library: library,
    source: source,
    whiteBalance: .neutral,
    exposure: .neutral,
    _selectedLUTID: _selectedLUTID
  )
  .environment(previewModels)
  .onAppear {
    previewModels.synchronize(lutIDs: library.luts.map(\.id))
    previewModels.updateContext(
      LUTPreviewContextID(
        sourceID: source?.id,
        libraryRevision: library.revision
      )
    )
  }
  .padding()
  .background(.background)
}

#Preview("Folder") {
  LUTFolderCell(title: "Folder")
}
