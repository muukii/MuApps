//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import FargMedia
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Integrates preview sources, LUT management, and app information.
struct FargSettingsView: View {

  let library: LUTLibrary
  let defaultVideoFolder: DefaultVideoFolderStore
  let previewSamples: LUTPreviewSampleLibrary
  @Environment(\.dismiss) private var dismiss

  @State private var pickedPreviewItem: PhotosPickerItem?
  @State private var pendingPreviewImage: PickedLUTPreviewImage?
  @State private var sampleLabel = ""
  @State private var sampleInputColorSpaceID: ColorSpaceDescriptor.ID?
  @State private var sampleBeingEdited: LUTPreviewSample?
  @State private var isSampleEditorPresented = false
  @State private var sampleToDelete: LUTPreviewSample?
  @State private var isShowingSampleDeleteConfirmation = false
  @State private var previewSources: [LUTPreviewSample.ID: LUTPreviewSourceImage]
  @State private var lutPreviewModels = LUTPreviewModelStore()
  @State private var errorMessage = ""
  @State private var isShowingError = false

  /// Creates Settings with an optional deterministic source for visual previews.
  init(
    library: LUTLibrary,
    defaultVideoFolder: DefaultVideoFolderStore,
    previewSamples: LUTPreviewSampleLibrary,
    initialPreviewSource: LUTPreviewSourceImage? = nil
  ) {
    self.library = library
    self.defaultVideoFolder = defaultVideoFolder
    self.previewSamples = previewSamples
    _previewSources = State(
      initialValue: initialPreviewSource.map {
        [LUTPreviewSample.technicalColorChart.id: $0]
      } ?? [:]
    )
  }

  var body: some View {
    let previewSource = previewSources[previewSamples.selectedSampleID]
    let previewSourceContext = PreviewSourceContext(source: previewSource)
    let content = FargSettingsList(
      library: library,
      defaultVideoFolder: defaultVideoFolder,
      previewSamples: previewSamples,
      previewSources: previewSources,
      pickedPreviewItem: $pickedPreviewItem,
      onSelectSample: selectSample,
      onEditSample: beginEditing,
      onDeleteSample: beginDeleting,
      onSetDefaultVideoFolder: setDefaultVideoFolder,
      onClearDefaultVideoFolder: clearDefaultVideoFolder
    )

    let navigation = NavigationStack {
      content
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .topBarLeading) {
            Button("Done") { dismiss() }
          }
        }
    }

    let samplePresentation =
      navigation
      .onChange(of: pickedPreviewItem) { _, item in
        loadPickedPreviewImage(item)
      }
      .sheet(
        isPresented: $isSampleEditorPresented,
        onDismiss: resetSampleEditor
      ) {
        PreviewSampleEditorSheet(
          mode: sampleEditorMode,
          label: $sampleLabel,
          inputColorSpaceID: $sampleInputColorSpaceID,
          onCancel: { isSampleEditorPresented = false },
          onSave: saveSample
        )
      }

    let destructivePresentation =
      samplePresentation
      .confirmationDialog(
        "Delete Preview Sample?",
        isPresented: $isShowingSampleDeleteConfirmation,
        presenting: sampleToDelete
      ) { sample in
        Button("Delete \(sample.label)", role: .destructive) {
          deleteSample(sample)
        }
        Button("Cancel", role: .cancel) {}
      } message: { sample in
        Text("The app-owned copy of \(sample.label) will be removed.")
      }

    return
      destructivePresentation
      .environment(lutPreviewModels)
      .alert("Settings Error", isPresented: $isShowingError) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(errorMessage)
      }
      .task {
        await library.refreshLinkedFolders()
      }
      .task(
        id: PreviewSourcesTaskID(
          selectedSampleID: previewSamples.selectedSampleID,
          samples: previewSamples.samples
        )
      ) {
        await loadPreviewSources()
      }
      .onChange(of: previewSourceContext, initial: true) { _, context in
        lutPreviewModels.updateContext(
          LUTPreviewContextID(
            sourceID: context.sourceID,
            libraryRevision: library.revision,
            lutInputColorSpace: context.inputColorSpace
          )
        )
      }
      .onChange(of: library.revision, initial: true) { _, revision in
        lutPreviewModels.synchronize(lutIDs: library.luts.map(\.id))
        lutPreviewModels.updateContext(
          LUTPreviewContextID(
            sourceID: previewSource?.id,
            libraryRevision: revision,
            lutInputColorSpace: previewSource?.inputColorSpace
          )
        )
      }
      .onDisappear {
        discardPendingPreviewImage()
      }
  }

  private var sampleEditorMode: PreviewSampleEditorMode {
    if sampleBeingEdited != nil {
      return .edit
    }
    return .add
  }

  private func loadPickedPreviewImage(_ item: PhotosPickerItem?) {
    guard let item else { return }
    Task {
      defer { pickedPreviewItem = nil }
      do {
        guard
          let image = try await item.loadTransferable(
            type: PickedLUTPreviewImage.self
          )
        else {
          return
        }
        pendingPreviewImage = image
        sampleBeingEdited = nil
        sampleLabel = ""
        sampleInputColorSpaceID = nil
        isSampleEditorPresented = true
      } catch {
        present(error)
      }
    }
  }

  private func saveSample() {
    if let sampleBeingEdited {
      do {
        try previewSamples.update(
          sampleBeingEdited,
          label: sampleLabel,
          inputColorSpaceID: sampleInputColorSpaceID
        )
        previewSources[sampleBeingEdited.id] = nil
        isSampleEditorPresented = false
      } catch {
        present(error)
      }
      return
    }

    guard let pendingPreviewImage else { return }
    let label = sampleLabel
    let inputColorSpaceID = sampleInputColorSpaceID
    self.pendingPreviewImage = nil
    isSampleEditorPresented = false
    Task {
      defer {
        try? FileManager.default.removeItem(at: pendingPreviewImage.url)
      }
      do {
        try await previewSamples.addSample(
          from: pendingPreviewImage.url,
          label: label,
          inputColorSpaceID: inputColorSpaceID
        )
      } catch {
        present(error)
      }
    }
  }

  private func discardPendingPreviewImage() {
    guard let pendingPreviewImage else { return }
    try? FileManager.default.removeItem(at: pendingPreviewImage.url)
    self.pendingPreviewImage = nil
  }

  private func resetSampleEditor() {
    sampleBeingEdited = nil
    sampleLabel = ""
    sampleInputColorSpaceID = nil
    discardPendingPreviewImage()
  }

  private func selectSample(_ sample: LUTPreviewSample) {
    do {
      try previewSamples.select(id: sample.id)
    } catch {
      present(error)
    }
  }

  private func beginEditing(_ sample: LUTPreviewSample) {
    guard sample.canEdit else { return }
    sampleBeingEdited = sample
    sampleLabel = sample.label
    sampleInputColorSpaceID = sample.inputColorSpaceID
    isSampleEditorPresented = true
  }

  private func beginDeleting(_ sample: LUTPreviewSample) {
    sampleToDelete = sample
    isShowingSampleDeleteConfirmation = true
  }

  private func deleteSample(_ sample: LUTPreviewSample) {
    do {
      try previewSamples.delete(sample)
      sampleToDelete = nil
    } catch {
      present(error)
    }
  }

  private func loadPreviewSources() async {
    let requestedSamples = previewSamples.samples
    let validSampleIDs = Set(requestedSamples.map(\.id))
    previewSources = previewSources.filter { validSampleIDs.contains($0.key) }

    var samplesToLoad = requestedSamples
    if let selectedIndex = samplesToLoad.firstIndex(
      where: { $0.id == previewSamples.selectedSampleID }
    ) {
      let selectedSample = samplesToLoad.remove(at: selectedIndex)
      samplesToLoad.insert(selectedSample, at: 0)
    }

    for sample in samplesToLoad where previewSources[sample.id] == nil {
      do {
        let source = try await previewSamples.loadImage(for: sample)
        guard
          Task.isCancelled == false,
          previewSamples.samples.contains(where: {
            $0 == sample
          })
        else {
          return
        }
        previewSources[sample.id] = source
      } catch is CancellationError {
        return
      } catch {
        guard Task.isCancelled == false else { return }
        if previewSamples.selectedSampleID == sample.id {
          previewSources[sample.id] = nil
          present(error)
        }
      }
    }
  }

  private func setDefaultVideoFolder(_ url: URL) {
    do {
      try defaultVideoFolder.setFolder(from: url)
    } catch {
      present(error)
    }
  }

  private func clearDefaultVideoFolder() {
    do {
      try defaultVideoFolder.clearFolder()
    } catch {
      present(error)
    }
  }

  private func present(_ error: any Error) {
    errorMessage = error.localizedDescription
    isShowingError = true
  }
}

/// Distinguishes creating a copied sample from editing its persisted metadata.
private enum PreviewSampleEditorMode {
  case add
  case edit

  var navigationTitle: LocalizedStringKey {
    switch self {
    case .add:
      "Add Preview Sample"
    case .edit:
      "Edit Preview Sample"
    }
  }

  var confirmationTitle: LocalizedStringKey {
    switch self {
    case .add:
      "Add"
    case .edit:
      "Save"
    }
  }
}

/// Edits the user-visible label and optional Camera Log pixel interpretation.
private struct PreviewSampleEditorSheet: View {

  let mode: PreviewSampleEditorMode
  @Binding var label: String
  @Binding var inputColorSpaceID: ColorSpaceDescriptor.ID?
  let onCancel: @MainActor @Sendable () -> Void
  let onSave: @MainActor @Sendable () -> Void

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Sample Name", text: $label)

          ColorSpaceSelectionMenu(
            "Camera Log Input",
            selectionID: $inputColorSpaceID,
            colorSpaces: ColorSpaceDescriptor.lutInputOptions,
            noSelectionTitle: "Unknown"
          )
        } footer: {
          Text(
            "Choose a Camera Log only when the imported pixels use that exact encoding. Choose Unknown when the Camera Log input cannot be verified."
          )
        }
      }
      .navigationTitle(mode.navigationTitle)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", role: .cancel, action: onCancel)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(mode.confirmationTitle, action: onSave)
            .disabled(isLabelInvalid)
        }
      }
    }
    .presentationDetents([.medium])
  }

  private var isLabelInvalid: Bool {
    label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
}

/// Orders the independently invalidating sections of the Settings list.
private struct FargSettingsList: View {

  let library: LUTLibrary
  let defaultVideoFolder: DefaultVideoFolderStore
  let previewSamples: LUTPreviewSampleLibrary
  let previewSources: [LUTPreviewSample.ID: LUTPreviewSourceImage]
  @Binding var pickedPreviewItem: PhotosPickerItem?
  let onSelectSample: @MainActor @Sendable (LUTPreviewSample) -> Void
  let onEditSample: @MainActor @Sendable (LUTPreviewSample) -> Void
  let onDeleteSample: @MainActor @Sendable (LUTPreviewSample) -> Void
  let onSetDefaultVideoFolder: @MainActor @Sendable (URL) -> Void
  let onClearDefaultVideoFolder: @MainActor @Sendable () -> Void

  var body: some View {
    let previewSource = previewSources[previewSamples.selectedSampleID]

    List {
      DefaultVideoFolderSection(
        folder: defaultVideoFolder.folder,
        onSelect: onSetDefaultVideoFolder,
        onClear: onClearDefaultVideoFolder
      )

      PreviewSamplesSection(
        samples: previewSamples.samples,
        selectedSampleID: previewSamples.selectedSampleID,
        previewSources: previewSources,
        pickedItem: $pickedPreviewItem,
        onSelect: onSelectSample,
        onEdit: onEditSample,
        onDelete: onDeleteSample
      )

      Section("LUT Library") {
        ForEach(LUTCollection.allCases, id: \.self) { collection in
          NavigationLink {
            LUTCollectionSettingsView(
              collection: collection,
              library: library,
              previewSource: previewSource
            )
          } label: {
            LabeledContent {
              Text(library.luts(in: collection).count, format: .number)
                .foregroundStyle(.secondary)
            } label: {
              Text(collection.title)
            }
          }
          .accessibilityIdentifier("lut-library-\(collection.rawValue)")
        }
      }

      Section("Help") {
        NavigationLink {
          LUTColorManagementGuideView()
        } label: {
          Label("LUT Color Management", systemImage: "circle.lefthalf.filled")
        }
        .accessibilityIdentifier("lut-color-management-guide")
      }

      Section("About") {
        Link(destination: FargExternalLinks.privacyPolicy) {
          Label("Privacy Policy", systemImage: "hand.raised")
        }
      }
    }
  }
}

/// Configures the Files directory used as the starting point for video import.
private struct DefaultVideoFolderSection: View {

  let folder: DefaultVideoFolder?
  let onSelect: @MainActor @Sendable (URL) -> Void
  let onClear: @MainActor @Sendable () -> Void

  @State private var isSelectingFolder = false
  @State private var selectionErrorMessage: String?

  var body: some View {
    Section {
      if let folder {
        LabeledContent {
          VStack(alignment: .trailing, spacing: 2) {
            Text(folder.displayName)
            if let volumeName = folder.volumeName, volumeName != folder.displayName {
              Text(volumeName)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
        } label: {
          Label("Default Folder", systemImage: "folder")
        }

        Button("Choose Another Folder", systemImage: "folder.badge.plus") {
          isSelectingFolder = true
        }

        Button(
          "Clear Default Folder",
          systemImage: "xmark.circle",
          role: .destructive,
          action: onClear
        )
      } else {
        Button("Choose Default Folder", systemImage: "folder.badge.plus") {
          isSelectingFolder = true
        }
      }
    } header: {
      Text("Video Import")
    } footer: {
      Text(
        "Files opens in this folder when its storage is available. Otherwise, Files uses its normal starting location."
      )
    }
    .fileImporter(
      isPresented: $isSelectingFolder,
      allowedContentTypes: [.folder]
    ) { result in
      switch result {
      case .success(let url):
        onSelect(url)
      case .failure(let error):
        if (error as? CocoaError)?.code != .userCancelled {
          selectionErrorMessage = error.localizedDescription
        }
      }
    }
    .alert(
      "Couldn't Choose Folder",
      isPresented: Binding(
        get: { selectionErrorMessage != nil },
        set: { if $0 == false { selectionErrorMessage = nil } }
      ),
      presenting: selectionErrorMessage
    ) { _ in
      Button("OK", role: .cancel) {}
    } message: { message in
      Text(message)
    }
  }
}

/// Reprioritizes decoding when the active sample or source membership changes.
private struct PreviewSourcesTaskID: Hashable {
  var selectedSampleID: LUTPreviewSample.ID
  var samples: [LUTPreviewSample]
}

/// Tracks the source fields that invalidate shared LUT preview render models.
private struct PreviewSourceContext: Hashable {

  var sourceID: String?
  var inputColorSpace: ColorSpaceDescriptor?

  init(source: LUTPreviewSourceImage?) {
    sourceID = source?.id
    inputColorSpace = source?.inputColorSpace
  }
}

/// Selects and manages the common labeled input used by every LUT result.
private struct PreviewSamplesSection: View {

  let samples: [LUTPreviewSample]
  let selectedSampleID: LUTPreviewSample.ID
  let previewSources: [LUTPreviewSample.ID: LUTPreviewSourceImage]
  @Binding var pickedItem: PhotosPickerItem?
  let onSelect: @MainActor @Sendable (LUTPreviewSample) -> Void
  let onEdit: @MainActor @Sendable (LUTPreviewSample) -> Void
  let onDelete: @MainActor @Sendable (LUTPreviewSample) -> Void

  var body: some View {
    Section {
      PreviewSampleRail(
        samples: samples,
        selectedSampleID: selectedSampleID,
        previewSources: previewSources,
        pickedItem: $pickedItem,
        onSelect: onSelect,
        onEdit: onEdit,
        onDelete: onDelete
      )
      .padding(.vertical, 8)
    } header: {
      Text("LUT Preview Source")
    } footer: {
      Text(
        "Tap a sample to use it in both LUT libraries. Its Camera Log input state is shown under the name. Touch and hold a custom sample to edit or delete it."
      )
    }
  }
}

/// Presents preview sources as a freely browsable, tap-selected strip.
private struct PreviewSampleRail: View {

  let samples: [LUTPreviewSample]
  let selectedSampleID: LUTPreviewSample.ID
  let previewSources: [LUTPreviewSample.ID: LUTPreviewSourceImage]
  @Binding var pickedItem: PhotosPickerItem?
  let onSelect: @MainActor @Sendable (LUTPreviewSample) -> Void
  let onEdit: @MainActor @Sendable (LUTPreviewSample) -> Void
  let onDelete: @MainActor @Sendable (LUTPreviewSample) -> Void

  var body: some View {
    ScrollView(.horizontal) {
      LazyHStack(alignment: .top, spacing: 12) {
        ForEach(samples) { sample in
          PreviewSampleRailItem(
            sample: sample,
            previewSource: previewSources[sample.id],
            isSelected: selectedSampleID == sample.id,
            onSelect: onSelect,
            onEdit: onEdit,
            onDelete: onDelete
          )
        }

        PreviewSampleAddItem(pickedItem: $pickedItem)
      }
    }
    .contentMargins(.horizontal, 8, for: .scrollContent)
    .scrollIndicators(.hidden)
  }
}

/// Adds per-sample editing actions without coupling them to the active sample.
private struct PreviewSampleRailItem: View {

  let sample: LUTPreviewSample
  let previewSource: LUTPreviewSourceImage?
  let isSelected: Bool
  let onSelect: @MainActor @Sendable (LUTPreviewSample) -> Void
  let onEdit: @MainActor @Sendable (LUTPreviewSample) -> Void
  let onDelete: @MainActor @Sendable (LUTPreviewSample) -> Void

  var body: some View {
    if sample.canEdit {
      PreviewSampleSelectionButton(
        sample: sample,
        previewSource: previewSource,
        isSelected: isSelected,
        onSelect: onSelect
      )
      .contextMenu {
        Button {
          onEdit(sample)
        } label: {
          Label("Edit Sample", systemImage: "pencil")
        }

        Button(role: .destructive) {
          onDelete(sample)
        } label: {
          Label("Delete Sample", systemImage: "trash")
        }
      }
      .accessibilityAction(named: "Edit Sample") {
        onEdit(sample)
      }
      .accessibilityAction(named: "Delete Sample") {
        onDelete(sample)
      }
    } else {
      PreviewSampleSelectionButton(
        sample: sample,
        previewSource: previewSource,
        isSelected: isSelected,
        onSelect: onSelect
      )
    }
  }
}

/// Selects one preview source while making the persisted state visible.
private struct PreviewSampleSelectionButton: View {

  let sample: LUTPreviewSample
  let previewSource: LUTPreviewSourceImage?
  let isSelected: Bool
  let onSelect: @MainActor @Sendable (LUTPreviewSample) -> Void

  var body: some View {
    Button {
      onSelect(sample)
    } label: {
      VStack(alignment: .leading, spacing: 8) {
        PreviewSampleThumbnail(
          previewSource: previewSource,
          isSelected: isSelected
        )

        Text(sample.label)
          .font(.subheadline.weight(isSelected ? .semibold : .regular))
          .foregroundStyle(isSelected ? Color.primary : Color.secondary)
          .lineLimit(1)
          .minimumScaleFactor(0.8)

        PreviewSampleInputLabel(sample: sample)
      }
      .frame(width: 144)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(sample.label)
    .accessibilityValue(inputAccessibilityValue)
    .accessibilityHint("Applies this sample to every LUT preview")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private var inputAccessibilityValue: String {
    if let inputColorSpace = sample.inputColorSpace {
      return inputColorSpace.name
    }
    if sample.hasUnsupportedInputColorSpace {
      return String(localized: "Unsupported Camera Log Input")
    }
    switch sample.source {
    case .builtIn:
      return "sRGB"
    case .imported:
      return String(localized: "Unknown")
    }
  }
}

/// Displays the verified chart profile or an imported sample's Log input state.
private struct PreviewSampleInputLabel: View {

  let sample: LUTPreviewSample

  var body: some View {
    Group {
      if let inputColorSpace = sample.inputColorSpace {
        Text(inputColorSpace.name)
      } else if sample.hasUnsupportedInputColorSpace {
        Text("Unsupported Camera Log Input")
      } else {
        switch sample.source {
        case .builtIn:
          Text(verbatim: "sRGB")
        case .imported:
          Text("Unknown")
        }
      }
    }
    .font(.caption2)
    .foregroundStyle(.secondary)
    .lineLimit(1)
    .minimumScaleFactor(0.8)
  }
}

/// Draws one source thumbnail and its explicit selection treatment.
private struct PreviewSampleThumbnail: View {

  let previewSource: LUTPreviewSourceImage?
  let isSelected: Bool

  var body: some View {
    Color.clear.overlay {
      ZStack {
        Color.secondary.opacity(0.12)

        if let previewSource {
          Image(decorative: previewSource.image, scale: 1)
            .resizable()
            .scaledToFill()
        } else {
          Image(systemName: "photo")
            .font(.title2)
            .foregroundStyle(.tertiary)
        }
      }
    }
    .frame(width: 144, height: 90)
    .clipped()
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(
          isSelected ? Color.accentColor : Color.secondary.opacity(0.18),
          lineWidth: isSelected ? 3 : 1
        )
    }
    .overlay(alignment: .topTrailing) {
      if isSelected {
        Image(systemName: "checkmark")
          .font(.caption.weight(.bold))
          .foregroundStyle(.white)
          .frame(width: 24, height: 24)
          .background(Color.accentColor, in: Circle())
          .padding(8)
      }
    }
  }
}

/// Keeps importing adjacent to the samples by placing it at the strip's end.
private struct PreviewSampleAddItem: View {

  @Binding var pickedItem: PhotosPickerItem?

  var body: some View {
    PhotosPicker(
      selection: $pickedItem,
      matching: .images
    ) {
      VStack(alignment: .leading, spacing: 8) {
        ZStack {
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.secondary.opacity(0.08))

          Image(systemName: "plus")
            .font(.title2.weight(.semibold))
            .foregroundStyle(.secondary)
        }
        .frame(width: 144, height: 90)

        Text("Add Sample")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      .frame(width: 144)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Add Sample Image")
  }
}

/// Stable public destinations exposed from the integrated Settings screen.
private enum FargExternalLinks {

  static let privacyPolicy = URL(
    string: "https://muukii.craft.me/sBSocrsnWchgZ1"
  )!
}

#Preview("Settings") {
  FargSettingsView(
    library: LUTLibrary(),
    defaultVideoFolder: DefaultVideoFolderStore(),
    previewSamples: LUTPreviewSampleLibrary(),
    initialPreviewSource: LUTPreviewSampleLibrary.makePreviewSource()
  )
}
