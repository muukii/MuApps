//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import FargMedia
import MuUI
import StateGraph
import SwiftUI

/// Selects the Look LUT while keeping the folder hierarchy of its library.
///
/// The compact form is one row for the current folder. The expanded form lists
/// that folder and everything below it, and fills the height it is given.
/// Neither form assumes a screen size: both lay out in the width they receive.
struct LookSelectorView: View {

  let library: LUTLibrary
  let previewContext: LookPreviewContext
  let contentPadding: CGFloat
  let selectedLUTID: Stored<LUT.ID?>
  /// Whether there is room to keep the list open instead of one row.
  let alwaysShowsList: Bool
  @Binding var navigation: LookSelectorNavigation
  let onOpenLibrary: @MainActor @Sendable () -> Void

  @State private var contractEditorLUT: LUT?

  var body: some View {
    let selectedID = selectedLUTID.wrappedValue
    let root = LookSelectorFolder(library: library, selectedLUTID: selectedID)

    LookSelectorContent(
      levels: levels(in: root, selectedLUTID: selectedID),
      isLibraryEmpty: root.isEmpty,
      selectedLUTID: selectedID,
      listMode: listMode,
      previewContext: previewContext,
      contentPadding: contentPadding,
      onOpenPath: { path in
        withAnimation(.smooth) { navigation.path = path }
      },
      onSelect: { path, lutID in
        // Pin the folder first: No Look must not send the user to the root.
        navigation.path = path
        selectedLUTID.wrappedValue = lutID
      },
      onExpand: { path in
        withAnimation(.smooth) {
          navigation = .init(path: path, isExpanded: true)
        }
      },
      onCollapse: {
        withAnimation(.smooth) {
          navigation.collapse(selectedLUTID: selectedLUTID.wrappedValue)
        }
      },
      onEditContract: { contractEditorLUT = $0 },
      onOpenLibrary: onOpenLibrary
    )
    .tintColor(.accentColor)
    // Beyond this size a thumbnail-wide name keeps only a few letters.
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .onChange(of: selectedID) { _, newID in
      // Shortcuts and library changes can select a LUT outside this folder.
      guard let newID, let current = levels(in: root, selectedLUTID: newID).last
      else { return }
      let isVisible: Bool
      switch listMode {
      case .row:
        isVisible = current.luts.contains { $0.id == newID }
      case .expanded, .always:
        isVisible = current.path(toLUT: newID) != nil
      }
      if isVisible == false {
        navigation.path = nil
      }
    }
    .sheet(item: $contractEditorLUT) { lut in
      LUTColorSpaceContractEditorSheet(lut: lut, library: library)
    }
  }

  private var listMode: LookSelectorListMode {
    if alwaysShowsList {
      return .always
    }
    return navigation.isExpanded ? .expanded : .row
  }

  /// A row opens at the selected LUT's folder. A permanent list opens with the
  /// whole library, already scrolled to that LUT.
  private func levels(
    in root: LookSelectorFolder,
    selectedLUTID: LUT.ID?
  ) -> [LookSelectorFolder] {
    navigation.levels(
      in: root,
      selectedLUTID: alwaysShowsList ? nil : selectedLUTID
    )
  }
}

/// How much of the library the selector shows at once.
private enum LookSelectorListMode {
  /// One row for the current folder.
  case row
  /// The current folder and everything below it, until the user closes it.
  case expanded
  /// The same list where it has a place of its own.
  case always
}

/// The inputs shared by every candidate still, apart from the candidate itself.
struct LookPreviewContext {

  let library: LUTLibrary
  let source: LUTPreviewSourceImage?
  let inputConversionMode: ColorGradeInputConversionMode
  let selectedBaseLUT: LUT?
  let whiteBalance: WhiteBalanceAdjustment
  let exposure: ExposureAdjustment
  let toneCurve: ToneCurveFeature.Curves
  let colorMixer: ColorMixerFeature.Bands
  let lutInputColorSpace: ColorSpaceDescriptor?

  /// The latest stopped frame through the active Input and this Look.
  func preview(for lut: LUT?) -> LUTPreviewImageView {
    let candidate = lut?.editorUnavailableReason == nil ? lut : nil
    return LUTPreviewImageView(
      source: source,
      lut: candidate,
      library: library,
      whiteBalance: whiteBalance,
      exposure: exposure,
      toneCurve: toneCurve,
      colorMixer: colorMixer,
      lutInputColorSpace: lutInputColorSpace,
      colorGradePlan: try? ColorGradePipelinePlan(
        inputConversionMode: inputConversionMode,
        baseLUT: selectedBaseLUT,
        lookLUT: candidate
      ),
      colorGradeRole: .look
    )
  }
}

// MARK: - Content

/// Lays out one hierarchy level from plain values.
private struct LookSelectorContent: View {

  /// From the root to the current folder. Never empty.
  let levels: [LookSelectorFolder]
  let isLibraryEmpty: Bool
  let selectedLUTID: LUT.ID?
  let listMode: LookSelectorListMode
  let previewContext: LookPreviewContext
  let contentPadding: CGFloat
  let onOpenPath: @MainActor @Sendable ([String]) -> Void
  let onSelect: @MainActor @Sendable ([String], LUT.ID?) -> Void
  let onExpand: @MainActor @Sendable ([String]) -> Void
  let onCollapse: @MainActor @Sendable () -> Void
  let onEditContract: @MainActor @Sendable (LUT) -> Void
  let onOpenLibrary: @MainActor @Sendable () -> Void

  private var currentFolder: LookSelectorFolder {
    levels[levels.count - 1]
  }

  /// Folder IDs below the root.
  private var currentPath: [String] {
    levels.dropFirst().map(\.id)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Space.s4) {
      LookSelectorHeader(
        levelNames: levels.map(\.name),
        listMode: isLibraryEmpty ? .always : listMode,
        onSelectLevel: { index in
          onOpenPath(Array(currentPath.prefix(index)))
        },
        onExpand: { onExpand(currentPath) },
        onCollapse: onCollapse
      )
      .padding(.leading, contentPadding)
      .padding(.trailing, contentPadding - DS.Space.s12)

      if isLibraryEmpty {
        LookSelectorEmptyState(onOpenLibrary: onOpenLibrary)
          .padding(.horizontal, contentPadding)
      } else {
        switch listMode {
        case .row:
          LookSelectorStrip(
            folder: currentFolder,
            selectedLUTID: selectedLUTID,
            previewContext: previewContext,
            contentPadding: contentPadding,
            onOpenFolder: { onOpenPath(currentPath + [$0]) },
            onSelect: { onSelect(currentPath, $0) },
            onEditContract: onEditContract
          )
        case .expanded, .always:
          LookSelectorGrid(
            sections: currentFolder.expandedSections,
            selectedLUTID: selectedLUTID,
            previewContext: previewContext,
            contentPadding: contentPadding,
            onOpenSection: { onOpenPath(currentPath + $0) },
            onSelect: { onSelect(currentPath, $0) },
            onEditContract: onEditContract
          )
          .id(currentFolder.id)
          .transition(.opacity)
        }
      }
    }
  }
}

// MARK: - Header

/// The current place in the hierarchy, and the two actions for this level.
private struct LookSelectorHeader: View {

  let levelNames: [String]
  let listMode: LookSelectorListMode
  let onSelectLevel: @MainActor @Sendable (Int) -> Void
  let onExpand: @MainActor @Sendable () -> Void
  let onCollapse: @MainActor @Sendable () -> Void

  @State private var isInfoPresented = false

  var body: some View {
    HStack(spacing: 0) {
      LookSelectorBreadcrumb(
        levelNames: levelNames,
        onSelectLevel: onSelectLevel
      )
      .frame(maxWidth: .infinity, alignment: .leading)

      switch listMode {
      case .row:
        Button("Show all LUTs", systemImage: "square.grid.2x2", action: onExpand)
          .modifier(LookSelectorIconButton())
      case .expanded:
        Button("Close list", systemImage: "chevron.down", action: onCollapse)
          .modifier(LookSelectorIconButton())
      case .always:
        EmptyView()
      }

      Button("About Look", systemImage: "info.circle") {
        isInfoPresented = true
      }
      .modifier(LookSelectorIconButton())
      .popover(isPresented: $isInfoPresented) {
        Text(
          "Applies a creative LUT after Input and Adjust. Unmanaged LUTs have no color space set. Touch and hold a LUT to set one."
        )
        .font(DS.Fonts.small)
        .foregroundStyle(DS.Meaning.text)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 260)
        .padding(DS.Space.s16)
        .presentationCompactAdaptation(.popover)
      }
    }
    .frame(minHeight: DS.Height.large)
  }
}

private struct LookSelectorIconButton: ViewModifier {

  func body(content: Content) -> some View {
    content
      .labelStyle(.iconOnly)
      .font(DS.Fonts.control)
      .foregroundStyle(DS.Meaning.textSecondary)
      .frame(width: DS.Height.large, height: DS.Height.large)
      .contentShape(Rectangle())
      .buttonStyle(.plain)
  }
}

/// The path to the current folder. Every ancestor is a way back.
private struct LookSelectorBreadcrumb: View {

  private enum Crumb: Hashable {
    case level(Int)
    /// Stands for the hidden levels and leads to the nearest of them.
    case hidden(nearest: Int)

    var target: Int {
      switch self {
      case .level(let index), .hidden(let index):
        return index
      }
    }
  }

  let levelNames: [String]
  let onSelectLevel: @MainActor @Sendable (Int) -> Void

  var body: some View {
    ViewThatFits(in: .horizontal) {
      ForEach(trails, id: \.self) { trail in
        HStack(spacing: DS.Space.s8) {
          ForEach(trail, id: \.self) { crumb in
            if crumb != trail.first {
              Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(DS.Meaning.textSecondary)
                .accessibilityHidden(true)
            }
            crumbView(crumb)
          }
        }
      }
    }
  }

  /// Trails from the most complete to the shortest. The first that fits wins,
  /// and only the last one may truncate a folder name.
  private var trails: [[Crumb]] {
    let current = levelNames.count - 1
    guard current > 0 else { return [[.level(0)]] }

    var trails = [levelNames.indices.map(Crumb.level)]
    if levelNames.count > 2 {
      trails.append([.level(0), .hidden(nearest: current - 1), .level(current)])
    }
    trails.append([.hidden(nearest: current - 1), .level(current)])
    return trails
  }

  @ViewBuilder
  private func crumbView(_ crumb: Crumb) -> some View {
    if crumb.target == levelNames.count - 1 {
      Text(levelNames[crumb.target])
        .font(DS.Fonts.control.weight(.semibold))
        .foregroundStyle(DS.Meaning.text)
        .lineLimit(1)
        .accessibilityAddTraits(.isHeader)
    } else {
      Button {
        onSelectLevel(crumb.target)
      } label: {
        Text(title(of: crumb))
          .font(DS.Fonts.control)
          .foregroundStyle(DS.Meaning.textSecondary)
          .lineLimit(1)
          .frame(minWidth: DS.Space.s24, minHeight: DS.Height.large)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Back to \(levelNames[crumb.target])")
    }
  }

  private func title(of crumb: Crumb) -> String {
    switch crumb {
    case .level(let index):
      return levelNames[index]
    case .hidden:
      return "…"
    }
  }
}

// MARK: - Strip

/// One row for a folder: No Look stays put while folders and LUTs scroll.
private struct LookSelectorStrip: View {

  let folder: LookSelectorFolder
  let selectedLUTID: LUT.ID?
  let previewContext: LookPreviewContext
  let contentPadding: CGFloat
  let onOpenFolder: @MainActor @Sendable (String) -> Void
  let onSelect: @MainActor @Sendable (LUT.ID?) -> Void
  let onEditContract: @MainActor @Sendable (LUT) -> Void

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      LookSelectorNoLookCell(
        thumbnailSize: CGSize(width: 52, height: LookSelectorMetrics.thumbnail),
        isSelected: selectedLUTID == nil,
        previewContext: previewContext,
        action: { onSelect(nil) }
      )
      .padding(.vertical, LookSelectorMetrics.ringOutset)
      .padding(.leading, contentPadding)
      .padding(.trailing, DS.Space.s12)

      Rectangle()
        .fill(DS.Meaning.separator)
        .frame(width: 1, height: LookSelectorMetrics.thumbnail)
        .padding(.top, LookSelectorMetrics.ringOutset)

      ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(alignment: .top, spacing: DS.Space.s12) {
            ForEach(folder.folders) { child in
              LookSelectorFolderCell(
                folder: child,
                selectedLUTID: selectedLUTID,
                previewContext: previewContext,
                action: { onOpenFolder(child.id) }
              )
            }
            ForEach(folder.luts) { lut in
              LookSelectorLUTCell(
                lut: lut,
                thumbnailSize: LookSelectorMetrics.stripThumbnailSize,
                isSelected: lut.id == selectedLUTID,
                previewContext: previewContext,
                action: { onSelect(lut.id) },
                onEditContract: { onEditContract(lut) }
              )
              .id(lut.id)
            }
            if folder.isEmpty {
              Text("No LUTs in this folder")
                .font(DS.Fonts.small)
                .foregroundStyle(DS.Meaning.textSecondary)
                .frame(height: LookSelectorMetrics.thumbnail)
            }
          }
          .padding(.vertical, LookSelectorMetrics.ringOutset)
          .padding(.leading, DS.Space.s12)
          .padding(.trailing, contentPadding)
        }
        .onAppear {
          if let selectedLUTID {
            proxy.scrollTo(selectedLUTID, anchor: .center)
          }
        }
      }
      // A new folder starts at its own beginning, or at the selected LUT.
      .id(folder.id)
      .transition(.opacity)
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}

// MARK: - Grid

/// Everything from the current folder down, in as many columns as fit.
private struct LookSelectorGrid: View {

  let sections: [LookSelectorSection]
  let selectedLUTID: LUT.ID?
  let previewContext: LookPreviewContext
  let contentPadding: CGFloat
  let onOpenSection: @MainActor @Sendable ([String]) -> Void
  let onSelect: @MainActor @Sendable (LUT.ID?) -> Void
  let onEditContract: @MainActor @Sendable (LUT) -> Void

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVGrid(
          columns: [
            GridItem(
              .adaptive(minimum: 72),
              spacing: DS.Space.s12,
              alignment: .top
            )
          ],
          alignment: .leading,
          spacing: DS.Space.s16
        ) {
          ForEach(sections) { section in
            Section {
              if section.id == sections.first?.id {
                LookSelectorNoLookCell(
                  thumbnailSize: nil,
                  isSelected: selectedLUTID == nil,
                  previewContext: previewContext,
                  action: { onSelect(nil) }
                )
              }
              ForEach(section.luts) { lut in
                LookSelectorLUTCell(
                  lut: lut,
                  thumbnailSize: nil,
                  isSelected: lut.id == selectedLUTID,
                  previewContext: previewContext,
                  action: { onSelect(lut.id) },
                  onEditContract: { onEditContract(lut) }
                )
                .id(lut.id)
              }
            } header: {
              LookSelectorSectionHeader(
                title: section.title,
                opensFolder: section.path.isEmpty == false,
                action: { onOpenSection(section.path) }
              )
            }
          }
        }
        .padding(.top, LookSelectorMetrics.ringOutset)
        .padding(.bottom, DS.Space.s24)
        .padding(.horizontal, contentPadding)
      }
      .onAppear {
        if let selectedLUTID {
          proxy.scrollTo(selectedLUTID, anchor: .center)
        }
      }
    }
  }
}

/// Names a section, and narrows the list to its folder when it is a subfolder.
private struct LookSelectorSectionHeader: View {

  let title: String
  let opensFolder: Bool
  let action: @MainActor @Sendable () -> Void

  var body: some View {
    if opensFolder {
      Button(action: action) {
        HStack(spacing: DS.Space.s4) {
          Text(title)
            .font(DS.Fonts.label)
          Image(systemName: "chevron.right")
            .font(.caption2.weight(.semibold))
            .accessibilityHidden(true)
        }
        .foregroundStyle(DS.Meaning.textSecondary)
        .frame(minHeight: DS.Height.large)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      // The taller target must not push the section away from its neighbors.
      .padding(.vertical, -DS.Space.s12)
      .accessibilityAddTraits(.isHeader)
      .accessibilityHint("Shows only this folder")
    } else {
      Text(title)
        .font(DS.Fonts.label)
        .foregroundStyle(DS.Meaning.textSecondary)
        .accessibilityAddTraits(.isHeader)
    }
  }
}

// MARK: - Cells

private enum LookSelectorMetrics {
  static let thumbnail: CGFloat = 84
  static let stripThumbnailSize = CGSize(width: thumbnail, height: thumbnail)
  /// The selection ring and its gap, drawn outside the thumbnail.
  static let ringOutset: CGFloat = 4
}

private struct LookSelectorNoLookCell: View {

  /// `nil` fills the column with a square.
  let thumbnailSize: CGSize?
  let isSelected: Bool
  let previewContext: LookPreviewContext
  let action: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: action) {
      LookSelectorCellLayout(
        title: "No Look",
        note: nil,
        isNoteEmphasized: false,
        isSelected: isSelected,
        thumbnailSize: thumbnailSize
      ) {
        previewContext.preview(for: nil)
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel("No Look")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

private struct LookSelectorLUTCell: View {

  let lut: LUT
  /// `nil` fills the column with a square.
  let thumbnailSize: CGSize?
  let isSelected: Bool
  let previewContext: LookPreviewContext
  let action: @MainActor @Sendable () -> Void
  let onEditContract: @MainActor @Sendable () -> Void

  @Environment(LUTPreviewModelStore.self) private var previewModels

  var body: some View {
    let unavailableReason = lut.editorUnavailableReason
    let note = unavailableReason ?? lut.editorColorNote

    Button(action: action) {
      LookSelectorCellLayout(
        title: lut.name,
        note: note,
        isNoteEmphasized: false,
        isSelected: isSelected,
        thumbnailSize: thumbnailSize
      ) {
        previewContext.preview(for: lut)
          .opacity(unavailableReason == nil ? 1 : 0.4)
      }
    }
    .buttonStyle(.plain)
    .disabled(unavailableReason != nil)
    .accessibilityLabel(lut.name)
    .accessibilityValue(note ?? "")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .contextMenu {
      Button(action: onEditContract) {
        Label {
          Text(lut.colorSpaceContractActionTitle)
        } icon: {
          Image(systemName: "pencil")
        }
      }
    } preview: {
      VStack(alignment: .leading, spacing: DS.Space.s4) {
        previewContext.preview(for: lut)
          .frame(width: 240, height: 240)
        VStack(alignment: .leading, spacing: 0) {
          Text(lut.name)
            .font(DS.Fonts.strong)
            .foregroundStyle(DS.Meaning.text)
          if let note {
            Text(note)
              .font(DS.Fonts.small)
              .foregroundStyle(DS.Meaning.textSecondary)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(DS.Space.s12)
      }
      .frame(width: 240)
      // The system hosts this preview outside the editor's hierarchy.
      .environment(previewModels)
    }
  }
}

/// A folder shown by what is in it.
private struct LookSelectorFolderCell: View {

  let folder: LookSelectorFolder
  let selectedLUTID: LUT.ID?
  let previewContext: LookPreviewContext
  let action: @MainActor @Sendable () -> Void

  var body: some View {
    let luts = folder.allLUTs
    let selectedLUT = luts.first { $0.id == selectedLUTID }

    Button(action: action) {
      LookSelectorCellLayout(
        title: folder.name,
        note: selectedLUT?.name ?? Self.countText(luts.count),
        isNoteEmphasized: selectedLUT != nil,
        isSelected: false,
        thumbnailSize: LookSelectorMetrics.stripThumbnailSize
      ) {
        LookSelectorFolderThumbnail(
          luts: Array(luts.lazy.filter { $0.editorUnavailableReason == nil }.prefix(4)),
          previewContext: previewContext
        )
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(folder.name), folder")
    .accessibilityValue(
      selectedLUT.map { "Contains the selected LUT, \($0.name)" }
        ?? Self.countText(luts.count)
    )
  }

  private static func countText(_ count: Int) -> String {
    count == 1 ? "1 LUT" : "\(count) LUTs"
  }
}

private struct LookSelectorFolderThumbnail: View {

  /// At most four.
  let luts: [LUT]
  let previewContext: LookPreviewContext

  var body: some View {
    Grid(horizontalSpacing: DS.Space.s4, verticalSpacing: DS.Space.s4) {
      GridRow {
        tile(at: 0)
        tile(at: 1)
      }
      GridRow {
        tile(at: 2)
        tile(at: 3)
      }
    }
    .padding(DS.Space.s8)
    .background(DS.Meaning.containerInner)
  }

  @ViewBuilder
  private func tile(at index: Int) -> some View {
    let shape = RoundedRectangle(
      cornerRadius: DS.Corner.concentric(in: DS.Corner.medium, gap: DS.Space.s8),
      style: .continuous
    )
    if luts.indices.contains(index) {
      previewContext.preview(for: luts[index])
        .clipShape(shape)
    } else {
      shape.fill(DS.Meaning.separator)
    }
  }
}

/// Aligns every cell's thumbnail and reserves the same height for its text, so
/// a lazy row never changes height while it scrolls.
private struct LookSelectorCellLayout<Thumbnail: View>: View {

  let title: String
  let note: String?
  let isNoteEmphasized: Bool
  let isSelected: Bool
  /// `nil` fills the column with a square.
  let thumbnailSize: CGSize?
  @ViewBuilder let thumbnail: Thumbnail

  @Environment(\.self) private var environment

  var body: some View {
    let tint = DS.Tint(environment)

    VStack(alignment: .leading, spacing: DS.Space.s8) {
      sizedThumbnail
        .clipShape(.rect(cornerRadius: DS.Corner.medium, style: .continuous))
        .overlay {
          if isSelected {
            RoundedRectangle(
              cornerRadius: DS.Corner.medium + LookSelectorMetrics.ringOutset,
              style: .continuous
            )
            .strokeBorder(tint.color, lineWidth: 2)
            .padding(-LookSelectorMetrics.ringOutset)
          }
        }

      ZStack(alignment: .topLeading) {
        VStack(alignment: .leading, spacing: 0) {
          Text(verbatim: "A\nA").font(DS.Fonts.label)
          Text(verbatim: "A").font(.footnote)
        }
        .hidden()

        VStack(alignment: .leading, spacing: 0) {
          Text(title)
            .font(DS.Fonts.label.weight(isSelected ? .semibold : .medium))
            .foregroundStyle(DS.Meaning.text)
            .lineLimit(2)
          if let note {
            Text(note)
              .font(.footnote)
              .foregroundStyle(isNoteEmphasized ? tint.ink : DS.Meaning.textSecondary)
              .lineLimit(1)
              .minimumScaleFactor(0.85)
          }
        }
        .multilineTextAlignment(.leading)
      }
    }
    .frame(width: thumbnailSize?.width, alignment: .leading)
    .contentShape(Rectangle())
  }

  @ViewBuilder
  private var sizedThumbnail: some View {
    if let thumbnailSize {
      thumbnail.frame(width: thumbnailSize.width, height: thumbnailSize.height)
    } else {
      thumbnail.aspectRatio(1, contentMode: .fit)
    }
  }
}

// MARK: - Empty State

private struct LookSelectorEmptyState: View {

  let onOpenLibrary: @MainActor @Sendable () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Space.s16) {
      Text("Import .cube files or link a folder to see your LUTs here.")
        .font(DS.Fonts.small)
        .foregroundStyle(DS.Meaning.textSecondary)
        .fixedSize(horizontal: false, vertical: true)

      ActionButton("Open LUT Library", .secondary, in: .row, action: onOpenLibrary)
    }
    .padding(.vertical, DS.Space.s8)
  }
}

#Preview("Look selector, empty library") {
  @Previewable let selectedLUTID: Stored<LUT.ID?> = .init(wrappedValue: nil)
  @Previewable @State var navigation = LookSelectorNavigation()
  @Previewable @State var previewModels = LUTPreviewModelStore()
  let library = LUTLibrary()

  LookSelectorView(
    library: library,
    previewContext: LookPreviewContext(
      library: library,
      source: LUTPreviewSampleLibrary.makePreviewSource(),
      inputConversionMode: .noConversion,
      selectedBaseLUT: nil,
      whiteBalance: .neutral,
      exposure: .neutral,
      toneCurve: .neutral,
      colorMixer: .neutral,
      lutInputColorSpace: nil
    ),
    contentPadding: 16,
    selectedLUTID: selectedLUTID,
    alwaysShowsList: false,
    navigation: $navigation,
    onOpenLibrary: {}
  )
  .environment(previewModels)
  .background(.background.secondary)
}
