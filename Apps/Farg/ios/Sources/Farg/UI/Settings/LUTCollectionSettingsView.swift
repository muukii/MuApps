//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import FargMedia
import SwiftUI
import UniformTypeIdentifiers

/// Manages one collection's imports and linked roots with the shared LUT tools.
/// Preview samples remain owned by Settings and apply to either collection.
struct LUTCollectionSettingsView: View {
  let collection: LUTCollection
  let library: LUTLibrary
  let previewSource: LUTPreviewSourceImage?

  @State private var isFileImporterPresented = false
  // Files dismisses its presentation before delivering a result. Keep the
  // request's mode available until that result has been handled.
  @State private var fileImporterMode = LUTFileImporterMode.files
  @State private var folderToUnlink: LUTFolderLink?
  @State private var errorMessage: String?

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
      isPresented: Binding(
        get: { folderToUnlink != nil },
        set: { if $0 == false { folderToUnlink = nil } }
      ),
      presenting: folderToUnlink
    ) { folder in
      Button("Unlink and Keep LUTs") { unlink(folder) }
      Button("Cancel", role: .cancel) {}
    } message: { folder in
      Text(
        "Färg will stop checking \(folder.displayName). Its current LUT copies will remain in this collection."
      )
    }
    .alert(
      "LUT Library Error",
      isPresented: Binding(
        get: { errorMessage != nil },
        set: { if $0 == false { errorMessage = nil } }
      ),
      presenting: errorMessage
    ) { _ in
      Button("OK", role: .cancel) {}
    } message: { message in
      Text(message)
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
  }

  private func unlink(_ folder: LUTFolderLink) {
    do {
      try library.unlinkFolder(folder)
      folderToUnlink = nil
    } catch { present(error) }
  }

  private func present(_ error: any Error) {
    errorMessage = error.localizedDescription
  }
}

/// The Files picker mode within a single collection.
fileprivate enum LUTFileImporterMode {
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
fileprivate struct LinkedLUTFoldersSection: View {

  let collections: [LUTFolderCollection]
  let errors: [String: String]
  let syncProgress: [String: LUTFolderSyncProgress]
  let previewSource: LUTPreviewSourceImage?
  let library: LUTLibrary
  let onUnlink: @MainActor @Sendable (String) -> Void
  let onMove: @MainActor @Sendable (String) -> Void

  private var isRefreshing: Bool {
    collections.contains { syncProgress[$0.id] != nil }
  }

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
fileprivate struct LinkedLUTFolderDisclosure: View {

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
fileprivate struct LUTFolderContents: View {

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
fileprivate struct LUTSubfolderDisclosure: View {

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
fileprivate struct ImportedLUTCollectionSection: View {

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

/// Connects one LUT row to live previews and its color-contract editor.
fileprivate struct LUTLibraryRow: View {

  let lut: LUT
  let previewSource: LUTPreviewSourceImage?
  let library: LUTLibrary

  var body: some View {
    NavigationLink {
      LUTColorSpaceContractEditorView(lut: lut, library: library)
    } label: {
      LUTLibraryRowContent(
        lut: lut,
        preview: LUTPreviewImageView(
          source: previewSource,
          lut: lut.editorRenderMode != nil ? lut : nil,
          library: library,
          unmanagedContractRendering: .directPixelValues
        )
      )
    }
    .buttonStyle(.plain)
  }

}

/// Displays LUT metadata around a caller-supplied preview without loading files.
/// The live row supplies its renderer; previews can supply a static image or color.
fileprivate struct LUTLibraryRowContent<Preview: View>: View {
  let lut: LUT
  let preview: Preview

  var body: some View {
    HStack(spacing: 12) {
      preview
        .frame(width: 112, height: 70)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
          if lut.editorRenderMode == nil {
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

  private var contractStatus: LUTContractPresentation {
    LUTContractPresentation(lut.colorSpaceContractStatus)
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

#Preview("LUT metadata") {
  let unmanaged = LUT(
    id: "preview-unmanaged",
    name: "Camera Log to Rec.709",
    format: .cube,
    dimension: 33,
    storedFileName: "preview.cube"
  )
  let needsReview = LUT(
    id: "preview-review",
    name: "Updated Film Look",
    format: .cube,
    dimension: 33,
    storedFileName: "preview-review.cube",
    colorSpaceContractRequiresReview: true
  )

  List {
    LUTLibraryRowContent(lut: unmanaged, preview: Rectangle().fill(.orange.gradient))
    LUTLibraryRowContent(lut: needsReview, preview: Rectangle().fill(.gray.gradient))
  }
}

/// Compact Settings presentation for one effective LUT contract state.
fileprivate struct LUTContractPresentation {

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
