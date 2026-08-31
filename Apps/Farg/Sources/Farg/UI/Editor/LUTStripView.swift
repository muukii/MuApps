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
  var videoInputNode: Stored<ColorSpaceDescriptor?>? = nil
  var inferredSourceColorSpace: ColorSpaceDescriptor? = nil
  let _selectedLUTID: Stored<LUT.ID?>
  var onReviewVideoInput: @MainActor @Sendable () -> Void = {}

  @State private var contractEditorLUT: LUT?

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
    // Value mutations update retained cells through the Stored node. Replace
    // the tree only when its catalog or selected clip identity changes.
    .id(
      LUTStripTreeIdentity(
        libraryRevision: library.revision,
        videoInputNodeID: videoInputNode.map(ObjectIdentifier.init),
        inferredSourceColorSpaceID: inferredSourceColorSpace?.id
      )
    )
    .sheet(item: $contractEditorLUT) { lut in
      LUTColorSpaceContractEditorSheet(lut: lut, library: library)
    }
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
        videoInputNode: videoInputNode,
        isSelected: selectedLUTID == nil
      ) {
        _selectedLUTID.wrappedValue = nil
      }

    case .lut(let lut):
      let unavailableReason = unavailableReason(for: lut)
      let contractActionTitle = colorSpaceContractActionTitle(for: lut)
      LUTPreviewCellBindingView(
        title: lut.name,
        fallbackSubtitle: unavailableReason ?? availableSubtitle(for: lut),
        source: source,
        lut: lut,
        library: library,
        whiteBalance: whiteBalance,
        exposure: exposure,
        toneCurve: toneCurve,
        videoInputNode: videoInputNode,
        inferredSourceColorSpace: inferredSourceColorSpace,
        unavailableReason: unavailableReason,
        isSelected: selectedLUTID == lut.id,
        contractActionTitle: contractActionTitle,
        onReviewVideoInput: onReviewVideoInput,
        onEditColorSpaceContract: {
          contractEditorLUT = lut
        },
        action: {
          guard unavailableReason == nil else { return }
          _selectedLUTID.wrappedValue = lut.id
        }
      )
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

  /// Describes the contract work required by the LUT's current warning state.
  private func colorSpaceContractActionTitle(
    for lut: LUT
  ) -> LocalizedStringResource {
    switch lut.colorSpaceContractStatus {
    case .unknown:
      "Set LUT Input and Output"
    case .needsReview:
      "Review LUT Input and Output"
    case .unsupportedInput, .unsupportedOutput:
      "Change LUT Input and Output"
    case .ready:
      "Edit LUT Input and Output"
    }
  }
}

/// A root or leaf entry displayed by the hierarchical LUT selector.
private enum LUTStripItem: Hashable {
  case original
  case lut(LUT)
}

/// Replaces retained folder levels only when their stable dependencies change.
private struct LUTStripTreeIdentity: Hashable {
  let libraryRevision: UInt
  let videoInputNodeID: ObjectIdentifier?
  let inferredSourceColorSpaceID: ColorSpaceDescriptor.ID?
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
  let videoInputNode: Stored<ColorSpaceDescriptor?>?
  let isSelected: Bool
  let action: @MainActor @Sendable () -> Void

  var body: some View {
    let lutInputColorSpace = videoInputNode?.wrappedValue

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

/// Observes Video Input at the retained LUT-cell invalidation boundary.
private struct LUTPreviewCellBindingView: View {

  let title: String
  let fallbackSubtitle: String?
  let source: LUTPreviewSourceImage?
  let lut: LUT
  let library: LUTLibrary
  let whiteBalance: WhiteBalanceAdjustment
  let exposure: ExposureAdjustment
  let toneCurve: ToneCurveEditorValue
  let videoInputNode: Stored<ColorSpaceDescriptor?>?
  let inferredSourceColorSpace: ColorSpaceDescriptor?
  let unavailableReason: String?
  let isSelected: Bool
  let contractActionTitle: LocalizedStringResource
  let onReviewVideoInput: @MainActor @Sendable () -> Void
  let onEditColorSpaceContract: @MainActor @Sendable () -> Void
  let action: @MainActor @Sendable () -> Void

  var body: some View {
    let lutInputColorSpace = videoInputNode?.wrappedValue
    let diagnostics = EditorLUTDiagnostics(
      lut: lut,
      selectedSourceInput: lutInputColorSpace,
      inferredSourceInput: inferredSourceColorSpace
    )
    let sourceInputDiagnostic = diagnostics?.sourceInput
    let warningReason = warningReason(
      sourceInputDiagnostic: sourceInputDiagnostic
    )

    LUTPreviewCell(
      title: title,
      subtitle: warningReason ?? fallbackSubtitle,
      source: source,
      lut: unavailableReason == nil ? lut : nil,
      library: library,
      whiteBalance: whiteBalance,
      exposure: exposure,
      toneCurve: toneCurve,
      lutInputColorSpace: lutInputColorSpace,
      warningReason: warningReason,
      unavailableReason: unavailableReason,
      isSelected: isSelected,
      sourceInputDiagnostic: sourceInputDiagnostic,
      contractActionTitle: contractActionTitle,
      onReviewVideoInput: onReviewVideoInput,
      onSetVideoInput: { colorSpace in
        videoInputNode?.wrappedValue = colorSpace
      },
      onEditColorSpaceContract: onEditColorSpaceContract,
      action: action
    )
  }

  private func warningReason(
    sourceInputDiagnostic: EditorLUTSourceInputDiagnostic?
  ) -> String? {
    if let sourceInputDiagnostic {
      switch sourceInputDiagnostic {
      case .inferredSourceIsAsRecorded, .unverifiedAsRecorded:
        return "Video Input: As Recorded"
      case .selectedSourceDoesNotMatchInference:
        return "Video Input Mismatch"
      }
    }
    switch lut.editorDiagnostic {
    case .unknown:
      return "Input/Output Unknown"
    case .finalRec709Transform, nil:
      return nil
    }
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
  let sourceInputDiagnostic: EditorLUTSourceInputDiagnostic?
  let contractActionTitle: LocalizedStringResource
  let onReviewVideoInput: @MainActor @Sendable () -> Void
  let onSetVideoInput: @MainActor @Sendable (ColorSpaceDescriptor) -> Void
  let onEditColorSpaceContract: @MainActor @Sendable () -> Void
  let action: @MainActor @Sendable () -> Void

  var body: some View {
    VStack(spacing: 0) {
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
              LUTUnknownContractBadge()
                .padding(3)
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
      .accessibilityAction(named: Text(contractActionTitle)) {
        onEditColorSpaceContract()
      }
    }
    .contentShape(Rectangle())
    .contextMenu {
      if let sourceInputDiagnostic {
        if let recommendedSourceInput =
          sourceInputDiagnostic.recommendedSourceInput
        {
          Button {
            onSetVideoInput(recommendedSourceInput)
          } label: {
            Label {
              Text("Use \(recommendedSourceInput.name) for Video Input")
            } icon: {
              Image(systemName: "camera.aperture")
            }
          }
        }

        Button(action: onReviewVideoInput) {
          Label("Review Video Input", systemImage: "slider.horizontal.3")
        }

        Divider()
      }

      Button(action: onEditColorSpaceContract) {
        Label {
          Text(contractActionTitle)
        } icon: {
          Image(systemName: "pencil")
        }
      }
    }
  }

  private var accessibilityHint: LocalizedStringResource {
    if unavailableReason != nil {
      return "Use its context action to configure this LUT before selecting it"
    }
    if warningReason != nil {
      return "Selects this LUT with an unresolved color-space warning"
    }
    return "Selects this LUT"
  }
}

/// Presents the Settings contract form without making the user leave Editor.
private struct LUTColorSpaceContractEditorSheet: View {

  let lut: LUT
  let library: LUTLibrary

  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      LUTColorSpaceContractEditorView(lut: lut, library: library)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", role: .cancel) {
              dismiss()
            }
          }
        }
    }
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
  }
}

#Preview("LUT strip") {
  @Previewable let _selectedLUTID: Stored<LUT.ID?> = .init(wrappedValue: nil)
  @Previewable let videoInputNode: Stored<ColorSpaceDescriptor?> = .init(
    wrappedValue: nil
  )
  @Previewable @State var previewModels = LUTPreviewModelStore()
  let library = LUTLibrary()
  let source = LUTPreviewSampleLibrary.makePreviewSource()

  LUTStripView(
    library: library,
    source: source,
    whiteBalance: .neutral,
    exposure: .neutral,
    videoInputNode: videoInputNode,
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
