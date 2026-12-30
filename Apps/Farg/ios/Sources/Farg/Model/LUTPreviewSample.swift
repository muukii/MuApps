//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreTransferable
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

/// A labeled still image used to preview every LUT under the same input.
///
/// An imported sample may declare the Camera Log encoding of its numeric pixel
/// values. That source interpretation is separate from each LUT's own contract.
nonisolated struct LUTPreviewSample: Identifiable, Codable, Hashable, Sendable {

  /// The storage backing a preview source.
  enum Source: Codable, Hashable, Sendable {
    /// A deterministic display-referred sRGB chart rendered by Farg.
    case builtIn
    /// A normalized JPEG in the app's Application Support directory.
    case imported(fileName: String)
  }

  /// The stable sample identity used by selection and render caches.
  var id: String
  /// The user-facing name shown beside every LUT result.
  var label: String
  /// The pixels used as the common LUT input.
  var source: Source
  /// An explicit Camera Log interpretation for imported numeric pixel values.
  ///
  /// `nil` means the Camera Log input is unknown. Image decoding may still honor
  /// ordinary ICC metadata, but that metadata is not a verified Log contract.
  /// The stable identifier lets a catalog update fail closed when an old Camera
  /// Log is no longer known.
  var inputColorSpaceID: ColorSpaceDescriptor.ID? = nil

  /// The supported Camera Log descriptor for the pixels, when explicitly set.
  var inputColorSpace: ColorSpaceDescriptor? {
    guard let inputColorSpaceID else { return nil }
    return ColorSpaceDescriptor.lutInputOptions.first {
      $0.id == inputColorSpaceID
    }
  }

  /// Whether persisted metadata names a Camera Log Farg can no longer decode.
  var hasUnsupportedInputColorSpace: Bool {
    inputColorSpaceID != nil && inputColorSpace == nil
  }

  var canEdit: Bool {
    if case .imported = source { return true }
    return false
  }

  /// The app-owned display-referred sample used on a fresh installation.
  static let technicalColorChart = LUTPreviewSample(
    id: "built-in.color-test",
    label: "Technical Color Chart",
    source: .builtIn
  )

  /// Compatibility spelling retained for the original built-in sample name.
  static let colorTest = technicalColorChart
}

/// A decoded, orientation-normalized source shared by visible LUT previews.
struct LUTPreviewSourceImage: Sendable {

  /// The longest pixel edge retained for cell and Settings preview rendering.
  nonisolated static let maximumPixelSize = 300

  /// Changes whenever a different still should invalidate rendered thumbnails.
  var id: String
  /// The source pixels before LUT evaluation, bounded by `maximumPixelSize`.
  nonisolated(unsafe) var image: CGImage
  /// An explicit Camera Log override; `nil` leaves that interpretation unknown.
  var inputColorSpace: ColorSpaceDescriptor?

  /// Creates a preview input and catches oversized producers in debug builds.
  nonisolated init(
    id: String,
    image: CGImage,
    inputColorSpace: ColorSpaceDescriptor? = nil
  ) {
    assert(
      max(image.width, image.height) <= Self.maximumPixelSize,
      "LUT preview sources must be pixel-bounded before cell rendering."
    )
    self.id = id
    self.image = image
    self.inputColorSpace = inputColorSpace
  }
}

/// An app-owned image copied from the temporary Photos picker representation.
struct PickedLUTPreviewImage: Transferable {

  let url: URL

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(contentType: .image) { image in
      SentTransferredFile(image.url)
    } importing: { received in
      let directory = FileManager.default.urls(
        for: .cachesDirectory,
        in: .userDomainMask
      )[0]
      .appendingPathComponent("PickedLUTPreviewImages", isDirectory: true)
      try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
      )
      let destination = directory.appendingPathComponent(
        "\(UUID().uuidString)-\(received.file.lastPathComponent)"
      )
      try FileManager.default.copyItem(at: received.file, to: destination)
      return PickedLUTPreviewImage(url: destination)
    }
  }
}

/// Persists the user's labeled LUT preview sources independently of LUTs.
@MainActor
@Observable
final class LUTPreviewSampleLibrary {

  enum SampleError: LocalizedError {
    case emptyLabel
    case invalidImage
    case missingImage(String)
    case unsupportedInputColorSpace(String)

    var errorDescription: String? {
      switch self {
      case .emptyLabel:
        return "Enter a label that identifies the sample or Log profile."
      case .invalidImage:
        return "The selected item could not be decoded as an image."
      case .missingImage(let label):
        return "The preview image for “\(label)” is missing."
      case .unsupportedInputColorSpace(let id):
        return "The Camera Log Input “\(id)” is not supported."
      }
    }
  }

  /// Built-in and user-added samples available to every LUT preview.
  private(set) var samples: [LUTPreviewSample] = [.technicalColorChart]

  /// The sample applied to Settings previews.
  private(set) var selectedSampleID = LUTPreviewSample.technicalColorChart.id

  private let fileManager = FileManager.default

  private let applicationSupport: URL

  init(applicationSupport: URL = .applicationSupportDirectory) {
    self.applicationSupport = applicationSupport
    load()
  }

  /// Makes one labeled sample the common input for all Settings previews.
  func select(id: LUTPreviewSample.ID) throws {
    guard
      id != selectedSampleID,
      samples.contains(where: { $0.id == id })
    else {
      return
    }
    let payload = PersistedSamples(
      samples: importedSamples,
      selectedSampleID: id
    )
    try persist(payload)
    selectedSampleID = id
  }

  /// Normalizes and saves a Photos image, then selects it for previewing.
  @discardableResult
  func addSample(
    from pickedURL: URL,
    label: String,
    inputColorSpaceID: ColorSpaceDescriptor.ID?
  ) async throws -> LUTPreviewSample {
    let normalizedLabel = try Self.normalized(label: label)
    _ = try Self.validatedInputColorSpace(id: inputColorSpaceID)
    let encodedImage = try await Task.detached(priority: .userInitiated) {
      try Self.makeNormalizedJPEG(from: pickedURL)
    }.value

    try fileManager.createDirectory(
      at: imageDirectory,
      withIntermediateDirectories: true
    )
    let fileName = "\(UUID().uuidString).jpg"
    let destination = imageDirectory.appendingPathComponent(fileName)
    try encodedImage.write(to: destination, options: .atomic)

    let sample = LUTPreviewSample(
      id: UUID().uuidString,
      label: normalizedLabel,
      source: .imported(fileName: fileName),
      inputColorSpaceID: inputColorSpaceID
    )
    let updatedSamples = importedSamples + [sample]
    do {
      try persist(
        PersistedSamples(
          samples: updatedSamples,
          selectedSampleID: sample.id
        )
      )
    } catch {
      try? fileManager.removeItem(at: destination)
      throw error
    }

    samples = [.technicalColorChart] + updatedSamples
    selectedSampleID = sample.id
    return sample
  }

  /// Updates an imported sample's label and pixel interpretation in one write.
  func update(
    _ sample: LUTPreviewSample,
    label: String,
    inputColorSpaceID: ColorSpaceDescriptor.ID?
  ) throws {
    guard sample.canEdit else { return }
    let normalizedLabel = try Self.normalized(label: label)
    _ = try Self.validatedInputColorSpace(id: inputColorSpaceID)
    var updatedSamples = importedSamples
    guard let index = updatedSamples.firstIndex(where: { $0.id == sample.id }) else {
      return
    }
    updatedSamples[index].label = normalizedLabel
    updatedSamples[index].inputColorSpaceID = inputColorSpaceID
    try persist(
      PersistedSamples(
        samples: updatedSamples,
        selectedSampleID: selectedSampleID
      )
    )
    samples = [.technicalColorChart] + updatedSamples
  }

  /// Deletes one user-added sample and falls back to the color chart if selected.
  func delete(_ sample: LUTPreviewSample) throws {
    guard sample.canEdit else { return }
    let updatedSamples = importedSamples.filter { $0.id != sample.id }
    let updatedSelection =
      selectedSampleID == sample.id
      ? LUTPreviewSample.technicalColorChart.id
      : selectedSampleID
    try persist(
      PersistedSamples(
        samples: updatedSamples,
        selectedSampleID: updatedSelection
      )
    )
    samples = [.technicalColorChart] + updatedSamples
    selectedSampleID = updatedSelection
    if case .imported(let fileName) = sample.source {
      try? fileManager.removeItem(
        at: imageDirectory.appendingPathComponent(fileName)
      )
    }
  }

  /// Decodes one preview sample without changing the persisted selection.
  func loadImage(for sample: LUTPreviewSample) async throws -> LUTPreviewSourceImage {
    let inputColorSpace = try Self.validatedInputColorSpace(
      id: sample.inputColorSpaceID
    )

    let image: CGImage
    switch sample.source {
    case .builtIn:
      image = try TechnicalColorChartRenderer.makeImage()
    case .imported(let fileName):
      let url = imageDirectory.appendingPathComponent(fileName)
      image = try await Task.detached(priority: .userInitiated) {
        do {
          return try Self.makeThumbnail(from: url)
        } catch {
          throw SampleError.missingImage(sample.label)
        }
      }.value
    }

    return LUTPreviewSourceImage(
      id: sample.id,
      image: image,
      inputColorSpace: inputColorSpace
    )
  }

  /// Supplies deterministic pixels to Xcode previews without touching storage.
  static func makePreviewSource() -> LUTPreviewSourceImage? {
    guard let image = try? TechnicalColorChartRenderer.makeImage() else {
      return nil
    }
    return LUTPreviewSourceImage(
      id: "preview.technical-color-chart",
      image: image
    )
  }

  // MARK: - Persistence

  /// The atomic metadata payload; image bytes are stored as separate files.
  private struct PersistedSamples: Codable {
    var samples: [LUTPreviewSample]
    var selectedSampleID: LUTPreviewSample.ID
  }

  private var importedSamples: [LUTPreviewSample] {
    samples.filter(\.canEdit)
  }

  private var imageDirectory: URL {
    applicationSupport.appendingPathComponent(
      "LUTPreviewSamples",
      isDirectory: true
    )
  }

  private var indexURL: URL {
    applicationSupport.appendingPathComponent("lut-preview-samples.json")
  }

  private func load() {
    guard
      let data = try? Data(contentsOf: indexURL),
      let payload = try? JSONDecoder().decode(PersistedSamples.self, from: data)
    else {
      return
    }
    samples = [.technicalColorChart] + payload.samples.filter(\.canEdit)
    selectedSampleID =
      samples.contains(where: { $0.id == payload.selectedSampleID })
      ? payload.selectedSampleID
      : LUTPreviewSample.technicalColorChart.id
  }

  private func persist(_ payload: PersistedSamples) throws {
    try fileManager.createDirectory(
      at: applicationSupport,
      withIntermediateDirectories: true
    )
    let data = try JSONEncoder().encode(payload)
    try data.write(to: indexURL, options: .atomic)
  }

  // MARK: - Image preparation

  private nonisolated static func normalized(label: String) throws -> String {
    let normalized = label.trimmingCharacters(in: .whitespacesAndNewlines)
    guard normalized.isEmpty == false else {
      throw SampleError.emptyLabel
    }
    return normalized
  }

  /// Resolves only Camera Log inputs that have a verified analytic decode.
  private nonisolated static func validatedInputColorSpace(
    id: ColorSpaceDescriptor.ID?
  ) throws -> ColorSpaceDescriptor? {
    guard let id else { return nil }
    guard
      let colorSpace = ColorSpaceDescriptor.lutInputOptions.first(where: {
        $0.id == id
      })
    else {
      throw SampleError.unsupportedInputColorSpace(id)
    }
    return colorSpace
  }

  /// Downsamples large Photos assets and bakes their EXIF orientation.
  private nonisolated static func makeNormalizedJPEG(from url: URL) throws -> Data {
    let image = try makeThumbnail(from: url)

    let data = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(
        data,
        UTType.jpeg.identifier as CFString,
        1,
        nil
      )
    else {
      throw SampleError.invalidImage
    }
    CGImageDestinationAddImage(
      destination,
      image,
      [
        kCGImageDestinationLossyCompressionQuality: 0.92
      ] as CFDictionary
    )
    guard CGImageDestinationFinalize(destination) else {
      throw SampleError.invalidImage
    }
    return data as Data
  }

  /// Decodes only the bounded preview representation instead of the full image.
  private nonisolated static func makeThumbnail(from url: URL) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
      throw SampleError.invalidImage
    }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize:
        LUTPreviewSourceImage.maximumPixelSize,
    ]
    guard
      let image = CGImageSourceCreateThumbnailAtIndex(
        source,
        0,
        options as CFDictionary
      )
    else {
      throw SampleError.invalidImage
    }
    return image
  }

}
