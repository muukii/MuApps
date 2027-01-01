//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import FargMedia
import SwiftUI

/// Edits the color-space contract for one app-owned LUT copy.
///
/// Selections are stored only when Save succeeds. A synchronized content
/// replacement reopens this view with both fields Unmanaged, forcing the user
/// to confirm the new bytes rather than silently inheriting stale semantics.
struct LUTColorSpaceContractEditorView: View {

  let lutID: LUT.ID
  let library: LUTLibrary

  @Environment(\.dismiss) private var dismiss
  @State private var inputColorSpaceID: ColorSpaceDescriptor.ID?
  @State private var outputColorSpaceID: ColorSpaceDescriptor.ID?
  @State private var observedContentDigest: String?
  @State private var errorMessage: String?

  init(lut: LUT, library: LUTLibrary) {
    self.lutID = lut.id
    self.library = library

    let contractIsCurrent =
      lut.colorSpaceContractRequiresReview != true
      && lut.contentDigest != nil
      && lut.colorSpaceContract?.contentDigest == lut.contentDigest
    _inputColorSpaceID = State(
      initialValue:
        contractIsCurrent ? lut.colorSpaceContract?.inputColorSpaceID : nil
    )
    _outputColorSpaceID = State(
      initialValue:
        contractIsCurrent ? lut.colorSpaceContract?.outputColorSpaceID : nil
    )
    _observedContentDigest = State(initialValue: lut.contentDigest)
  }

  var body: some View {
    Form {
      Section {
        ColorSpaceSelectionMenu(
          "Input",
          selectionID: $inputColorSpaceID,
          colorSpaces: ColorSpaceDescriptor.lutContractInputOptions,
          noSelectionTitle: "Unmanaged"
        )

        ColorSpaceSelectionMenu(
          "Output",
          selectionID: $outputColorSpaceID,
          colorSpaces: ColorSpaceDescriptor.lutContractOutputOptions,
          noSelectionTitle: "Unmanaged"
        )
      } header: {
        Text("Color Space Contract")
      } footer: {
        Text(
          "Input and Output are independent. Unmanaged passes numeric values without inferring a color space; each Managed boundary is honored by Preview and Export."
        )
      }

      Section("Render Status") {
        Label(selectionStatus.title, systemImage: selectionStatus.symbolName)
          .foregroundStyle(selectionStatus.color)

        if let detail = selectionStatus.detail {
          Text(detail)
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }

      if let lut = library.lut(id: lutID), let digest = lut.contentDigest {
        Section("File Identity") {
          LabeledContent("SHA-256") {
            Text(digest.prefix(12))
              .font(.system(.caption, design: .monospaced))
              .foregroundStyle(.secondary)
          }
        }
      }
    }
    .navigationTitle(library.lut(id: lutID)?.name ?? "LUT")
    .navigationBarTitleDisplayMode(.inline)
    .onChange(of: library.lut(id: lutID)?.contentDigest) { _, digest in
      guard digest != observedContentDigest else { return }
      observedContentDigest = digest
      inputColorSpaceID = nil
      outputColorSpaceID = nil
    }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button("Save", action: save)
      }
    }
    .alert(
      "Couldn't Save LUT Contract",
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

  private var selectionStatus: SelectionStatus {
    if case .needsReview = library.lut(id: lutID)?.colorSpaceContractStatus,
      inputColorSpaceID == nil,
      outputColorSpaceID == nil
    {
      return .needsReview
    }
    let input = inputColorSpaceID.flatMap(ColorSpaceDescriptor.registered(id:))
    let output = outputColorSpaceID.flatMap(ColorSpaceDescriptor.registered(id:))
    guard inputColorSpaceID == nil || input != nil else {
      return .needsReview
    }
    guard outputColorSpaceID == nil || output != nil else {
      return .needsReview
    }
    if let input, input.supportsLUTInputEncoding == false {
      return .unsupportedInput(input.name)
    }
    if let output, output.supportsLUTOutputDecoding == false {
      return .unsupportedOutput(output.name)
    }
    if input == nil && output == nil {
      return .unmanaged
    }
    if input == nil || output == nil {
      return .partiallyManaged
    }
    if let output, output != .Standard.rec709Gamma24 {
      return .readyWithFinalTransform(output.name)
    }
    return .ready
  }

  private func save() {
    do {
      try library.setColorSpaceContract(
        for: lutID,
        expectedContentDigest: observedContentDigest,
        inputColorSpaceID: inputColorSpaceID,
        outputColorSpaceID: outputColorSpaceID
      )
      dismiss()
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}

private enum SelectionStatus {
  case unmanaged
  case partiallyManaged
  case needsReview
  case unsupportedInput(String)
  case unsupportedOutput(String)
  case readyWithFinalTransform(String)
  case ready

  var title: String {
    switch self {
    case .unmanaged: "Unmanaged"
    case .partiallyManaged: "Ready with Unmanaged Handoff"
    case .needsReview: "Needs Review"
    case .unsupportedInput: "Input Transform Required"
    case .unsupportedOutput: "Output Transform Required"
    case .readyWithFinalTransform: "Ready with Final Transform"
    case .ready: "Ready"
    }
  }

  var symbolName: String {
    switch self {
    case .unmanaged: "arrow.left.arrow.right.circle"
    case .partiallyManaged: "exclamationmark.triangle"
    case .needsReview, .unsupportedInput, .unsupportedOutput,
      .readyWithFinalTransform:
      "exclamationmark.triangle"
    case .ready: "checkmark.circle"
    }
  }

  var color: Color {
    switch self {
    case .unmanaged: .secondary
    case .partiallyManaged: .orange
    case .needsReview, .unsupportedInput, .unsupportedOutput,
      .readyWithFinalTransform:
      .orange
    case .ready: .green
    }
  }

  var detail: String? {
    switch self {
    case .unmanaged:
      "Input and Output pass numeric values directly. This is immediately renderable and makes no byte-specific color-space claim."
    case .partiallyManaged:
      "Farg honors the Managed boundary and passes the Unmanaged handoff without inferring its missing color space."
    case .needsReview:
      "The LUT file changed. Confirm Input and Output again for the new content."
    case .unsupportedInput(let name):
      "Farg stores \(name), but cannot yet encode it at the LUT boundary."
    case .unsupportedOutput(let name):
      "Farg stores \(name), but cannot yet decode it for final delivery."
    case .readyWithFinalTransform(let name):
      "Farg decodes \(name) and converts it to Rec.709 for Preview and Export. This technical conversion adds no manufacturer display look or tone mapping."
    case .ready:
      "This contract can be used by Preview and Export."
    }
  }
}
