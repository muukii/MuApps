//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import CoreGraphics
import CoreImage
import Foundation
import ToneCurveCore

/// Selects the deliberately unmanaged boundary for an Unknown LUT thumbnail.
nonisolated enum LUTPreviewUnknownContractRendering: Hashable, Sendable {

  /// Preserves the Editor's source-aware pre-contract compatibility behavior.
  case editorCompatibility

  /// Evaluates the cube against the source's untagged stored pixel values.
  case directPixelValues
}

/// The exact color boundary evaluated by the still-preview renderer.
nonisolated enum LUTPreviewRenderMode: Hashable, Sendable {

  /// An Unknown contract rendered through one explicit unmanaged behavior.
  case unknown(LUTPreviewUnknownContractRendering)

  /// A complete contract rendered through its declared Input and Output.
  case colorManaged(ResolvedLUTColorSpaceContract)
}

/// The file-backed, lightweight input needed to render one LUT thumbnail.
struct LUTPreviewRecipe: Sendable {

  var lutID: String
  var name: String
  var format: LUT.Format
  var fileURL: URL
  /// Confirmed color management or one explicit Unknown inspection boundary.
  var renderMode: LUTPreviewRenderMode
}

/// Holds a decoded LUT as an object suitable for actor-owned `NSCache` storage.
private final class LUTPreviewFeatureCacheEntry {

  let feature: ColorCubeFeature

  nonisolated init(feature: ColorCubeFeature) {
    self.feature = feature
  }
}

/// Render-significant values used to coalesce and cache one LUT still.
private nonisolated struct LUTPreviewRenderKey: Hashable, Sendable {

  let sourceID: String
  let itemKey: String
  let libraryRevision: UInt
  let whiteBalanceTemperature: Double
  let whiteBalanceTint: Double
  let exposureEV: Double
  let toneCurveIdentity: ToneCurveRenderIdentity?
  let lutInputColorSpace: ColorSpaceDescriptor?
  let lutRenderMode: LUTPreviewRenderMode?
}

/// Bridges the value-semantic render key to `NSCache`'s object-key contract.
private nonisolated final class LUTPreviewRenderCacheKey: NSObject {

  let value: LUTPreviewRenderKey

  init(_ value: LUTPreviewRenderKey) {
    self.value = value
  }

  override var hash: Int { value.hashValue }

  override func isEqual(_ object: Any?) -> Bool {
    guard let other = object as? LUTPreviewRenderCacheKey else { return false }
    return value == other.value
  }
}

/// Coordinates concurrent still-preview rendering and its thumbnail cache.
///
/// The actor serializes cache and in-flight request bookkeeping only. LUT
/// decoding and image rendering run independently on the concurrent executor.
actor LUTPreviewRenderer {

  static let shared = LUTPreviewRenderer()

  enum RenderError: LocalizedError {
    case failedToCreateImage

    var errorDescription: String? {
      "Färg could not render this LUT preview."
    }
  }

  private let imageCache = NSCache<LUTPreviewRenderCacheKey, CGImage>()
  private let featureCache = NSCache<NSString, LUTPreviewFeatureCacheEntry>()
  private var renderingTasks: [LUTPreviewRenderKey: Task<CGImage, any Error>] = [:]
  private var featureLoadingTasks: [String: Task<ColorCubeFeature, any Error>] = [:]

  init() {
    imageCache.countLimit = 160
    imageCache.totalCostLimit = 96 * 1_024 * 1_024
    featureCache.countLimit = 32
    featureCache.totalCostLimit = 64 * 1_024 * 1_024
  }

  /// Returns cached or newly rendered source interpretation, adjustments, and
  /// optional LUT processing.
  func render(
    source: LUTPreviewSourceImage,
    recipe: LUTPreviewRecipe?,
    whiteBalance: WhiteBalanceAdjustment = .neutral,
    exposure: ExposureAdjustment = .neutral,
    toneCurve: ToneCurveEditorValue = .neutral,
    lutInputColorSpace: ColorSpaceDescriptor? = nil,
    libraryRevision: UInt
  ) async throws -> CGImage {
    let toneCurveIdentity = ToneCurveRenderIdentity(activeValue: toneCurve)
    guard
      recipe != nil
        || whiteBalance.isNeutral == false
        || exposure.isNeutral == false
        || toneCurveIdentity != nil
        || lutInputColorSpace?.cameraLogSpecification != nil
    else {
      return source.image
    }
    let itemKey = recipe.map { "lut:\($0.lutID)" } ?? "original"
    let key = LUTPreviewRenderKey(
      sourceID: source.id,
      itemKey: itemKey,
      libraryRevision: libraryRevision,
      whiteBalanceTemperature: whiteBalance.temperature,
      whiteBalanceTint: whiteBalance.tint,
      exposureEV: exposure.ev,
      toneCurveIdentity: toneCurveIdentity,
      lutInputColorSpace: lutInputColorSpace,
      lutRenderMode: recipe?.renderMode
    )
    let cacheKey = LUTPreviewRenderCacheKey(key)
    if let cached = imageCache.object(forKey: cacheKey) {
      return cached
    }
    if let renderingTask = renderingTasks[key] {
      return try await renderingTask.value
    }

    let renderingTask = Task { @concurrent [self] in
      let lutFeature: ColorCubeFeature?
      if let recipe {
        lutFeature = try await feature(
          for: recipe,
          libraryRevision: libraryRevision
        )
      } else {
        lutFeature = nil
      }
      return try Self.makeImage(
        source: source,
        feature: lutFeature,
        lutRenderMode: recipe?.renderMode,
        whiteBalance: whiteBalance,
        exposure: exposure,
        toneCurve: toneCurve,
        lutInputColorSpace: lutInputColorSpace
      )
    }
    renderingTasks[key] = renderingTask

    do {
      let image = try await renderingTask.value
      imageCache.setObject(
        image,
        forKey: cacheKey,
        cost: image.bytesPerRow * image.height
      )
      renderingTasks.removeValue(forKey: key)
      return image
    } catch {
      renderingTasks.removeValue(forKey: key)
      throw error
    }
  }

  /// Returns one decoded LUT, coalescing cache misses across source images.
  private func feature(
    for recipe: LUTPreviewRecipe,
    libraryRevision: UInt
  ) async throws -> ColorCubeFeature {
    let key = "\(recipe.lutID)|\(libraryRevision)"
    if let cached = featureCache.object(forKey: key as NSString) {
      return cached.feature
    }
    if let loadingTask = featureLoadingTasks[key] {
      return try await loadingTask.value
    }

    let loadingTask = Task { @concurrent in
      try Self.makeFeature(recipe: recipe)
    }
    featureLoadingTasks[key] = loadingTask

    do {
      let feature = try await loadingTask.value
      featureCache.setObject(
        LUTPreviewFeatureCacheEntry(feature: feature),
        forKey: key as NSString,
        cost: feature.cubeData.count
      )
      featureLoadingTasks.removeValue(forKey: key)
      return feature
    } catch {
      featureLoadingTasks.removeValue(forKey: key)
      throw error
    }
  }

  /// Decodes one file-backed LUT without retaining temporary parser objects.
  private nonisolated static func makeFeature(
    recipe: LUTPreviewRecipe
  ) throws -> ColorCubeFeature {
    try autoreleasepool {
      switch recipe.format {
      case .cube:
        return try ColorCubeFeature(
          contentsOfCubeFile: recipe.fileURL,
          id: FeatureID(rawValue: recipe.lutID),
          name: recipe.name,
          amount: 1
        )
      case .image:
        return try ColorCubeFeature(
          cubeImageAt: recipe.fileURL,
          id: FeatureID(rawValue: recipe.lutID),
          name: recipe.name,
          amount: 1
        )
      }
    }
  }

  /// Materializes one result from already-decoded LUT data.
  private nonisolated static func makeImage(
    source: LUTPreviewSourceImage,
    feature: ColorCubeFeature?,
    lutRenderMode: LUTPreviewRenderMode?,
    whiteBalance: WhiteBalanceAdjustment,
    exposure: ExposureAdjustment,
    toneCurve: ToneCurveEditorValue,
    lutInputColorSpace: ColorSpaceDescriptor?
  ) throws -> CGImage {
    try autoreleasepool {
      let usesDirectPixelValues: Bool = {
        guard let lutRenderMode else { return false }
        switch lutRenderMode {
        case .unknown(let rendering):
          switch rendering {
          case .editorCompatibility:
            return false
          case .directPixelValues:
            return true
          }
        case .colorManaged:
          return false
        }
      }()
      let usesSourceInputTransform =
        usesDirectPixelValues == false
        && lutInputColorSpace?.cameraLogSpecification != nil
      var features: [MainFeature] = []
      if usesSourceInputTransform, let lutInputColorSpace {
        features.append(
          .effect(
            CameraLogDecodeFeature(inputColorSpace: lutInputColorSpace)
          )
        )
      }
      features.append(.effect(whiteBalance.feature))
      features.append(.effect(exposure.feature))
      features.append(.effect(FargToneCurveFeature(value: toneCurve)))
      if let feature, let lutRenderMode {
        switch lutRenderMode {
        case .unknown(let rendering):
          switch rendering {
          case .editorCompatibility:
            if usesSourceInputTransform {
              features.append(
                .effect(
                  DaVinciIntermediateLUTFeature(lut: feature, amount: 1)
                )
              )
            } else {
              features.append(.effect(feature))
            }
          case .directPixelValues:
            features.append(.effect(feature))
          }
        case .colorManaged(let contract):
          features.append(
            .effect(
              ColorManagedLUTFeature(
                lut: feature,
                amount: 1,
                inputColorSpace: contract.inputColorSpace,
                outputColorSpace: contract.outputColorSpace
              )
            )
          )
        }
      }
      let document = EditingDocument(
        mainTree: MainTree(features: features)
      )
      let sourceImage =
        usesSourceInputTransform || usesDirectPixelValues
        ? CIImage(
          cgImage: source.image,
          options: [.colorSpace: NSNull()]
        )
        : CIImage(cgImage: source.image)
      let output = try ParametricImageRenderer().makeImage(
        from: sourceImage,
        document: document
      )
      guard
        let rendered = FargCIContext.shared.createCGImage(
          output,
          from: output.extent,
          format: .RGBA8,
          colorSpace:
            usesSourceInputTransform || feature != nil
            ? FargVideoOutputColorSpace.rec709.coreMediaDeliveryColorSpace
            : source.image.colorSpace
              ?? CGColorSpace(name: CGColorSpace.sRGB)!,
          deferred: false
        )
      else {
        throw RenderError.failedToCreateImage
      }
      return rendered
    }
  }
}
