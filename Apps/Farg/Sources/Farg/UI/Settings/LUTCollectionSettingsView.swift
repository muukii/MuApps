//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import SwiftUI
import UniformTypeIdentifiers

/// Manages one collection's imports and linked roots with the shared LUT tools.
/// Preview samples remain owned by Settings and apply to either collection.
struct LUTCollectionSettingsView: View {
  let collection: LUTCollection
  let library: LUTLibrary
  let previewSource: LUTPreviewSourceImage?

  @State private var isFileImporterPresented = false
  @State private var fileImporterMode = LUTFileImporterMode.files
  @State private var folderToUnlink: LUTFolderLink?
  @State private var isShowingUnlinkConfirmation = false
  @State private var errorMessage = ""
  @State private var isShowingError = false

  var body: some View {
    let folders = library.linkedFolderCollections(in: collection)
    List {
      Section {
        Button {
          fileImporterMode = .files
          isFileImporterPresented = true
        } label: {
          Label("Import LUT Files", systemImage: "doc.badge.plus")
        }
        .accessibilityIdentifier("import-\(collection.rawValue)-luts")
        Button {
          fileImporterMode = .folder
          isFileImporterPresented = true
        } label: {
          Label("Link LUT Folder", systemImage: "folder.badge.plus")
        }
        .accessibilityIdentifier("link-\(collection.rawValue)-lut-folder")
      } footer: {
        switch collection {
        case .base:
          Text(
            "Add LUTs for the Base LUT selector in Input. Files and linked folders are managed separately from Look LUTs."
          )
        case .look:
          Text(
            "Add LUTs for the Look selector. Files and linked folders are managed separately from Base LUTs."
          )
        }
      }

      ImportedLUTCollectionSection(
        luts: library.importedLUTs(in: collection),
        previewSource: previewSource,
        library: library,
        onDelete: delete,
        onMove: move
      )
      LinkedLUTFoldersSection(
        collections: folders,
        errors: library.linkedFolderErrors,
        syncProgress: library.linkedFolderSyncProgress,
        isRefreshing: folders.contains { library.linkedFolderSyncProgress[$0.id] != nil },
        previewSource: previewSource,
        library: library,
        onUnlink: beginUnlinking,
        onMove: moveFolder
      )
    }
    .navigationTitle(Text(collection.title))
    .navigationBarTitleDisplayMode(.inline)
    .refreshable { await library.refreshLinkedFolders() }
    .fileImporter(
      isPresented: $isFileImporterPresented,
      allowedContentTypes: fileImporterMode.allowedContentTypes,
      allowsMultipleSelection: fileImporterMode.allowsMultipleSelection
    ) { result in
      handleFileImport(result, mode: fileImporterMode)
    }
    .confirmationDialog(
      "Unlink LUT Folder?",
      isPresented: $isShowingUnlinkConfirmation,
      presenting: folderToUnlink
    ) { folder in
      Button("Unlink and Keep LUTs") { unlink(folder) }
      Button("Cancel", role: .cancel) {}
    } message: { folder in
      Text(
        "Färg will stop checking \(folder.displayName). Its current LUT copies will remain in this collection."
      )
    }
    .alert("LUT Library Error", isPresented: $isShowingError) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(errorMessage)
    }
  }

  private func handleFileImport(
    _ result: Result<[URL], any Error>,
    mode: LUTFileImporterMode
  ) {
    switch result {
    case .success(let urls):
      switch mode {
      case .files:
        for url in urls {
          do { try library.importLUT(from: url, into: collection) } catch { present(error) }
        }
      case .folder:
        if let url = urls.first {
          Task {
            do { try await library.linkFolder(from: url, into: collection) } catch {
              present(error)
            }
          }
        }
      }
    case .failure(let error): present(error)
    }
  }

  private func delete(_ lut: LUT) {
    do { try library.delete(lut) } catch { present(error) }
  }

  private func move(_ lut: LUT) {
    do { try library.move(lut, to: collection.other) } catch { present(error) }
  }

  private func moveFolder(_ id: String) {
    do { try library.moveFolder(id: id, to: collection.other) } catch { present(error) }
  }

  private func beginUnlinking(_ id: String) {
    folderToUnlink = library.linkedFolders.first { $0.id == id }
    isShowingUnlinkConfirmation = folderToUnlink != nil
  }

  private func unlink(_ folder: LUTFolderLink) {
    do {
      try library.unlinkFolder(folder)
      folderToUnlink = nil
    } catch { present(error) }
  }

  private func present(_ error: any Error) {
    errorMessage = error.localizedDescription
    isShowingError = true
  }
}

/// The Files picker mode within a single collection.
private enum LUTFileImporterMode {
  case files
  case folder

  var allowedContentTypes: [UTType] {
    switch self {
    case .files:
      LUTLibrary.importableContentTypes
    case .folder:
      [.folder]
    }
  }

  var allowsMultipleSelection: Bool {
    switch self {
    case .files:
      true
    case .folder:
      false
    }
  }
}

/// The linked directories and their current synchronization state.
private struct LinkedLUTFoldersSection: View {

  let collections: [LUTFolderCollection]
  let errors: [String: String]
  let syncProgress: [String: LUTFolderSyncProgress]
  let isRefreshing: Bool
  let previewSource: LUTPreviewSourceImage?
  let library: LUTLibrary
  let onUnlink: @MainActor @Sendable (String) -> Void
  let onMove: @MainActor @Sendable (String) -> Void

  var body: some View {
    Section {
      if collections.isEmpty {
        ContentUnavailableView(
          "No Linked Folders",
          systemImage: "folder",
          description: Text(
            "Link a Files folder to import and keep its LUTs synchronized automatically."
          )
        )
      } else {
        ForEach(collections) { collection in
          LinkedLUTFolderDisclosure(
            folderName: collection.name,
            lastSyncedAt: collection.lastSyncedAt,
            luts: collection.luts,
            folders: collection.folders,
            syncProgress: syncProgress[collection.id],
            errorMessage: errors[collection.id],
            previewSource: previewSource,
            library: library
          )
          .contextMenu {
            Button(collection.collection.other.moveActionTitle, systemImage: "folder") {
              onMove(collection.id)
            }
            Button("Unlink", systemImage: "link.badge.minus") {
              onUnlink(collection.id)
            }
          }
          .swipeActions {
            Button {
              onUnlink(collection.id)
            } label: {
              Label("Unlink", systemImage: "link.badge.minus")
            }
            .tint(.orange)
          }
        }
      }
    } header: {
      HStack {
        Text("Linked Folders")
        Spacer()
        if isRefreshing {
          ProgressView()
            .controlSize(.small)
            .accessibilityLabel("Scanning linked LUT folders")
        }
      }
    } footer: {
      Text(
        "Linked folders are synchronized automatically while the app is active. Pull to refresh at any time."
      )
    }
  }
}

/// One linked root directory with its synchronized Files hierarchy.
private struct LinkedLUTFolderDisclosure: View {

  let folderName: String
  let lastSyncedAt: Date?
  let luts: [LUT]
  let folders: [LUTFolderNode]
  let syncProgress: LUTFolderSyncProgress?
  let errorMessage: String?
  let previewSource: LUTPreviewSourceImage?
  let library: LUTLibrary

  var body: some View {
    DisclosureGroup {
      if luts.isEmpty, folders.isEmpty {
        Text("No supported LUTs")
          .foregroundStyle(.secondary)
      } else {
        LUTFolderContents(
          luts: luts,
          folders: folders,
          previewSource: previewSource,
          library: library
        )
      }
    } label: {
      HStack(spacing: 12) {
        Image(systemName: "folder")
          .foregroundStyle(.tint)

        VStack(alignment: .leading, spacing: 3) {
          Text(folderName)
            .font(.body)

          if let syncProgress {
            Text(syncProgress.description)
              .font(.caption)
              .foregroundStyle(.secondary)
          } else if let errorMessage {
            Text(errorMessage)
              .font(.caption)
              .foregroundStyle(.red)
              .lineLimit(2)
          } else if let lastSyncedAt {
            Text(
              "Synced \(lastSyncedAt, format: .relative(presentation: .named))",
              comment: "Status showing when a linked LUT folder was most recently synchronized."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
          } else {
            Text("Waiting to sync")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
      }
    }
  }
}

extension LUTFolderSyncProgress {

  fileprivate var description: String {
    switch phase {
    case .scanning:
      return "Scanning folder…"
    case .copying:
      return countedDescription(verb: "Copying")
    case .validating:
      return countedDescription(verb: "Validating")
    case .installing:
      return countedDescription(verb: "Installing")
    }
  }

  fileprivate func countedDescription(verb: String) -> String {
    guard let totalCount else {
      return "\(verb)…"
    }
    return "\(verb) \(completedCount) of \(totalCount)…"
  }
}

/// The direct LUT files and nested directories below one linked directory.
private struct LUTFolderContents: View {

  let luts: [LUT]
  let folders: [LUTFolderNode]
  let previewSource: LUTPreviewSourceImage?
  let library: LUTLibrary

  var body: some View {
    ForEach(luts) { lut in
      LUTLibraryRow(
        lut: lut,
        previewSource: previewSource,
        library: library
      )
    }

    ForEach(folders) { folder in
      LUTSubfolderDisclosure(
        folderName: folder.name,
        luts: folder.luts,
        folders: folder.folders,
        previewSource: previewSource,
        library: library
      )
    }
  }
}

/// One nested linked directory that preserves its Files path position.
private struct LUTSubfolderDisclosure: View {

  let folderName: String
  let luts: [LUT]
  let folders: [LUTFolderNode]
  let previewSource: LUTPreviewSourceImage?
  let library: LUTLibrary

  var body: some View {
    DisclosureGroup {
      LUTFolderContents(
        luts: luts,
        folders: folders,
        previewSource: previewSource,
        library: library
      )
    } label: {
      Label(folderName, systemImage: "folder")
    }
  }
}

/// LUT files imported independently from linked directories.
private struct ImportedLUTCollectionSection: View {

  let luts: [LUT]
  let previewSource: LUTPreviewSourceImage?
  let library: LUTLibrary
  let onDelete: @MainActor @Sendable (LUT) -> Void
  let onMove: @MainActor @Sendable (LUT) -> Void

  var body: some View {
    Section {
      if luts.isEmpty {
        Text("No imported LUTs")
          .foregroundStyle(.secondary)
      } else {
        ForEach(luts) { lut in
          LUTLibraryRow(
            lut: lut,
            previewSource: previewSource,
            library: library
          )
          .contextMenu {
            Button(lut.collection.other.moveActionTitle, systemImage: "folder") {
              onMove(lut)
            }
          }
          .swipeActions {
            if lut.canDeleteManually {
              Button(role: .destructive) {
                onDelete(lut)
              } label: {
                Label("Delete", systemImage: "trash")
              }
            }
          }
        }
      }
    } header: {
      Text("Imported LUTs")
    } footer: {
      Text(
        "Imported files belong to this collection. Touch and hold a file to move it to the other collection."
      )
    }
  }
}

/// A stable, single-root list row for one app-owned LUT copy.
private struct LUTLibraryRow: View {

  let lut: LUT
  let previewSource: LUTPreviewSourceImage?
  let library: LUTLibrary

  var body: some View {
    NavigationLink {
      LUTColorSpaceContractEditorView(lut: lut, library: library)
    } label: {
      HStack(spacing: 12) {
        LUTPreviewImageView(
          source: previewSource,
          lut: canRenderLUTPreview ? lut : nil,
          library: library,
          unmanagedContractRendering: .directPixelValues
        )
        .frame(width: 112, height: 70)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
          if canRenderLUTPreview == false {
            ZStack {
              Color.black.opacity(0.32)
              Image(systemName: contractStatus.symbolName)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
            }
          }
        }
        .accessibilityHidden(true)

        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 6) {
            Image(systemName: symbolName)
              .foregroundStyle(.secondary)
              .accessibilityHidden(true)
            Text(lut.name)
              .lineLimit(2)
          }

          Text("\(formatTitle) • \(lut.dimension)³")
            .font(.caption)
            .foregroundStyle(.secondary)

          switch lut.colorSpaceContractStatus {
          case .unmanaged:
            HStack(spacing: 4) {
              LUTUnmanagedContractBadge()
              Text("Input/Output Unmanaged")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

          case .needsReview, .unsupportedInput, .unsupportedOutput, .ready:
            Label(contractStatus.title, systemImage: contractStatus.symbolName)
              .font(.caption)
              .foregroundStyle(contractStatus.color)
              .labelStyle(.titleAndIcon)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.vertical, 4)
      .accessibilityElement(children: .contain)
      .accessibilityLabel("\(lut.name), \(contractStatus.title)")
    }
    .buttonStyle(.plain)
  }

  private var contractStatus: LUTContractPresentation {
    LUTContractPresentation(lut.colorSpaceContractStatus)
  }

  /// Allows direct Unmanaged inspection without rendering stale or unsupported LUTs.
  private var canRenderLUTPreview: Bool {
    switch lut.colorSpaceContractStatus {
    case .unmanaged, .ready:
      return true
    case .needsReview, .unsupportedInput, .unsupportedOutput:
      return false
    }
  }

  private var symbolName: String {
    switch lut.format {
    case .cube:
      return "cube"
    case .image:
      return "photo"
    }
  }

  private var formatTitle: LocalizedStringResource {
    switch lut.format {
    case .cube:
      return "Cube"
    case .image:
      return "Image"
    }
  }
}

/// Compact Settings presentation for one effective LUT contract state.
private struct LUTContractPresentation {

  var title: String
  var symbolName: String
  var color: Color

  init(_ status: LUTColorSpaceContractStatus) {
    switch status {
    case .unmanaged:
      self.init(
        title: "Input/Output Unmanaged",
        symbolName: "exclamationmark.triangle.fill",
        color: .secondary
      )
    case .needsReview:
      self.init(
        title: "Needs Review",
        symbolName: "exclamationmark.triangle",
        color: .orange
      )
    case .unsupportedInput:
      self.init(
        title: "Unsupported Input",
        symbolName: "exclamationmark.triangle",
        color: .orange
      )
    case .unsupportedOutput:
      self.init(
        title: "Output Transform",
        symbolName: "exclamationmark.triangle",
        color: .orange
      )
    case .ready(let contract):
      if contract.inputColorSpace == nil || contract.outputColorSpace == nil {
        self.init(
          title: "Unmanaged Handoff",
          symbolName: "exclamationmark.triangle",
          color: .orange
        )
      } else if contract.requiresFinalRec709Transform {
        self.init(
          title: "Final Transform",
          symbolName: "exclamationmark.triangle",
          color: .orange
        )
      } else {
        self.init(
          title: "Ready",
          symbolName: "checkmark.circle",
          color: .green
        )
      }
    }
  }

  private init(title: String, symbolName: String, color: Color) {
    self.title = title
    self.symbolName = symbolName
    self.color = color
  }
}
