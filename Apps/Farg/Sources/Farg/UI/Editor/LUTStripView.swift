//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import StateGraph
import SwiftUI

/// A role-aware LUT selector rendered from the latest stopped source frame.
///
/// Both roles start with the shared White Balance, Exposure, Curve, and Mixer.
/// A Base candidate then stops after its candidate Base. A Look candidate also
/// retains the active Input strategy before evaluating its candidate.
struct LUTStripView: View {

  let role: ColorGradeLUTRole
  let inputConversionMode: ColorGradeInputConversionMode
  let selectedBaseLUT: LUT?
  let library: LUTLibrary
  let source: LUTPreviewSourceImage?
  let whiteBalance: WhiteBalanceAdjustment
  let exposure: ExposureAdjustment
  var toneCurve: ToneCurveFeature.Curves = .neutral
  var colorMixer: ColorMixerFeature.Bands = .neutral
  var videoInputNode: Stored<ColorSpaceDescriptor?>? = nil
  let selectedLUTID: Stored<LUT.ID?>

  @State private var contractEditorLUT: LUT?

  var body: some View {
    HorizontalFolderView(
      items: rootItems,
      initialPath: selectedFolderPath,
      itemView: itemView,
      folderView: { name in
        LUTFolderCell(title: name)
      }
    )
    .id(
      LUTStripTreeIdentity(
        libraryRevision: library.revision,
        role: role,
        videoInputNodeID: videoInputNode.map(ObjectIdentifier.init)
      )
    )
    .sheet(item: $contractEditorLUT) { lut in
      LUTColorSpaceContractEditorSheet(lut: lut, library: library)
    }
  }

  private var rootItems: [FileSystemNode<LUTStripItem>] {
    let collection = LUTCollection(role: role)
    var imports = library.importedLUTs(in: collection)
    if let selectedID = selectedLUTID.wrappedValue,
      let selected = library.lut(id: selectedID),
      selected.collection != collection
    {
      // Organization must not silently change an existing grade or hide its LUT.
      imports.insert(selected, at: 0)
    }
    let importedItems = imports.map {
      FileSystemNode<LUTStripItem>.file(id: "lut:\($0.id)", value: .lut($0))
    }
    let linkedFolderItems = library.linkedFolderCollections(in: collection).map { collection in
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

  private var selectedFolderPath: [String] {
    guard
      let selectedID = selectedLUTID.wrappedValue,
      let selectedLUT = library.lut(id: selectedID),
      let origin = selectedLUT.linkedFolderOrigin,
      let collection = library.linkedFolderCollections(in: LUTCollection(role: role)).first(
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
      LUTRolePreviewCell(
        title: emptySelectionTitle,
        subtitle: nil,
        source: source,
        candidateLUT: nil,
        pipelinePlan: try? candidatePlan(for: nil),
        role: role,
        library: library,
        whiteBalance: whiteBalance,
        exposure: exposure,
        toneCurve: toneCurve,
        colorMixer: colorMixer,
        lutInputColorSpace: videoInputNode?.wrappedValue,
        unavailableReason: nil,
        isSelected: selectedLUTID.wrappedValue == nil,
        contractActionTitle: nil,
        onEditColorSpaceContract: {},
        action: { selectedLUTID.wrappedValue = nil }
      )

    case .lut(let lut):
      let unavailableReason = unavailableReason(for: lut)
      LUTRolePreviewCell(
        title: lut.name,
        subtitle: unavailableReason ?? availableSubtitle(for: lut),
        source: source,
        candidateLUT: unavailableReason == nil ? lut : nil,
        pipelinePlan:
          unavailableReason == nil ? try? candidatePlan(for: lut) : nil,
        role: role,
        library: library,
        whiteBalance: whiteBalance,
        exposure: exposure,
        toneCurve: toneCurve,
        colorMixer: colorMixer,
        lutInputColorSpace: videoInputNode?.wrappedValue,
        unavailableReason: unavailableReason,
        isSelected: selectedLUTID.wrappedValue == lut.id,
        contractActionTitle: colorSpaceContractActionTitle(for: lut),
        onEditColorSpaceContract: { contractEditorLUT = lut },
        action: {
          guard unavailableReason == nil else { return }
          selectedLUTID.wrappedValue = lut.id
        }
      )
    }
  }

  private var emptySelectionTitle: String {
    switch role {
    case .base:
      return "No Base"
    case .look:
      return "No Look"
    }
  }

  /// Builds the exact candidate path required by this strip's semantic role.
  private func candidatePlan(for candidate: LUT?) throws
    -> ColorGradePipelinePlan
  {
    switch role {
    case .base:
      return try ColorGradePipelinePlan(
        inputConversionMode: .baseLUT,
        baseLUT: candidate,
        lookLUT: nil
      )
    case .look:
      return try ColorGradePipelinePlan(
        inputConversionMode: inputConversionMode,
        baseLUT: selectedBaseLUT,
        lookLUT: candidate
      )
    }
  }

  private func availableSubtitle(for lut: LUT) -> String? {
    switch lut.editorRenderMode {
    case .unmanaged:
      return "Unmanaged"
    case .colorManaged(let contract):
      if contract.inputColorSpace == nil || contract.outputColorSpace == nil {
        return "Unmanaged Handoff"
      }
      if contract.requiresFinalRec709Transform {
        return "Final Rec.709 Transform"
      }
      return originLabel(for: lut)
    case nil:
      return nil
    }
  }

  private func originLabel(for lut: LUT) -> String? {
    guard let origin = lut.linkedFolderOrigin else { return nil }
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

  private func unavailableReason(for lut: LUT) -> String? {
    switch lut.colorSpaceContractStatus {
    case .unmanaged, .ready:
      return nil
    case .needsReview:
      return "Needs Review"
    case .unsupportedInput:
      return "Unsupported Input"
    case .unsupportedOutput:
      return "Unsupported Output"
    }
  }

  private func colorSpaceContractActionTitle(
    for lut: LUT
  ) -> LocalizedStringResource {
    switch lut.colorSpaceContractStatus {
    case .unmanaged:
      return "Manage LUT Input and Output"
    case .needsReview:
      return "Review LUT Input and Output"
    case .unsupportedInput, .unsupportedOutput:
      return "Change LUT Input and Output"
    case .ready:
      return "Edit LUT Input and Output"
    }
  }
}

private enum LUTStripItem: Hashable {
  case original
  case lut(LUT)
}

private struct LUTStripTreeIdentity: Hashable {
  let libraryRevision: UInt
  let role: ColorGradeLUTRole
  let videoInputNodeID: ObjectIdentifier?
}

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

private struct LUTRolePreviewCell: View {

  let title: String
  let subtitle: String?
  let source: LUTPreviewSourceImage?
  let candidateLUT: LUT?
  let pipelinePlan: ColorGradePipelinePlan?
  let role: ColorGradeLUTRole
  let library: LUTLibrary
  let whiteBalance: WhiteBalanceAdjustment
  let exposure: ExposureAdjustment
  let toneCurve: ToneCurveFeature.Curves
  let colorMixer: ColorMixerFeature.Bands
  let lutInputColorSpace: ColorSpaceDescriptor?
  let unavailableReason: String?
  let isSelected: Bool
  let contractActionTitle: LocalizedStringResource?
  let onEditColorSpaceContract: @MainActor @Sendable () -> Void
  let action: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 7) {
        LUTPreviewImageView(
          source: source,
          lut: candidateLUT,
          library: library,
          whiteBalance: whiteBalance,
          exposure: exposure,
          toneCurve: toneCurve,
          colorMixer: colorMixer,
          lutInputColorSpace: lutInputColorSpace,
          colorGradePlan: pipelinePlan,
          colorGradeRole: role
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
          if showsUnmanagedBadge {
            LUTUnmanagedContractBadge()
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
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .contextMenu {
      if let contractActionTitle {
        Button(action: onEditColorSpaceContract) {
          Label {
            Text(contractActionTitle)
          } icon: {
            Image(systemName: "pencil")
          }
        }
      }
    }
  }

  private var showsUnmanagedBadge: Bool {
    guard let candidateLUT else { return false }
    switch candidateLUT.editorRenderMode {
    case .unmanaged:
      return true
    case .colorManaged(let contract):
      return contract.inputColorSpace == nil
        || contract.outputColorSpace == nil
    case nil:
      return false
    }
  }
}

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
  @Previewable let selectedLUTID: Stored<LUT.ID?> = .init(wrappedValue: nil)
  @Previewable let videoInputNode: Stored<ColorSpaceDescriptor?> = .init(
    wrappedValue: nil
  )
  @Previewable @State var previewModels = LUTPreviewModelStore()
  let library = LUTLibrary()
  let source = LUTPreviewSampleLibrary.makePreviewSource()

  LUTStripView(
    role: .look,
    inputConversionMode: .noConversion,
    selectedBaseLUT: nil,
    library: library,
    source: source,
    whiteBalance: .neutral,
    exposure: .neutral,
    videoInputNode: videoInputNode,
    selectedLUTID: selectedLUTID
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
